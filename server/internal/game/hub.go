package game

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"projeto-mmorpg/server/internal/auth"
)

const minMoveInterval = 100 * time.Millisecond

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 1024,
	CheckOrigin: func(r *http.Request) bool {
		return true
	},
}

type PlayerState struct {
	CharacterID int64  `json:"character_id"`
	Name        string `json:"name"`
	RealmID     int16  `json:"realm_id"`
	RealmCode   string `json:"realm_code"`
	Level       int    `json:"level"`
	HP          int    `json:"hp"`
	MaxHP       int    `json:"max_hp"`
	MP          int    `json:"mp"`
	MaxMP       int    `json:"max_mp"`
	MapID       string `json:"map_id"`
	PosX        int    `json:"pos_x"`
	PosY        int    `json:"pos_y"`
}

type incomingMessage struct {
	Type string `json:"type"`
	DX   int    `json:"dx,omitempty"`
	DY   int    `json:"dy,omitempty"`
	Text string `json:"text,omitempty"`
}

type Client struct {
	conn     *websocket.Conn
	writeMu  sync.Mutex
	state    PlayerState
	lastMove time.Time
}

func (c *Client) sendJSON(payload any) error {
	c.writeMu.Lock()
	defer c.writeMu.Unlock()
	_ = c.conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	return c.conn.WriteJSON(payload)
}

type Hub struct {
	db        *pgxpool.Pool
	jwtSecret string
	mu        sync.RWMutex
	realms    map[int16]map[int64]*Client
}

func NewHub(db *pgxpool.Pool, jwtSecret string) *Hub {
	return &Hub{
		db:        db,
		jwtSecret: jwtSecret,
		realms:    make(map[int16]map[int64]*Client),
	}
}

func (h *Hub) HandleWS(w http.ResponseWriter, r *http.Request) {
	tokenStr := strings.TrimSpace(r.URL.Query().Get("token"))
	if tokenStr == "" {
		header := r.Header.Get("Authorization")
		if strings.HasPrefix(header, "Bearer ") {
			tokenStr = strings.TrimSpace(strings.TrimPrefix(header, "Bearer "))
		}
	}
	if tokenStr == "" {
		http.Error(w, "token em falta", http.StatusUnauthorized)
		return
	}

	claims, err := auth.ParseToken(tokenStr, h.jwtSecret)
	if err != nil {
		http.Error(w, "sessão inválida ou expirada", http.StatusUnauthorized)
		return
	}

	charID, err := strconv.ParseInt(r.URL.Query().Get("character_id"), 10, 64)
	if err != nil || charID <= 0 {
		http.Error(w, "character_id inválido", http.StatusBadRequest)
		return
	}

	var state PlayerState
	var isAlive bool
	err = h.db.QueryRow(
		r.Context(),
		`SELECT c.id, c.name, c.realm_id, r.code, c.level, c.hp, c.max_hp, c.mp, c.max_mp, c.map_id, c.pos_x, c.pos_y, c.is_alive
		 FROM characters c
		 JOIN realms r ON r.id = c.realm_id
		 WHERE c.id = $1 AND c.account_id = $2`,
		charID, claims.AccountID,
	).Scan(
		&state.CharacterID, &state.Name, &state.RealmID, &state.RealmCode,
		&state.Level, &state.HP, &state.MaxHP, &state.MP, &state.MaxMP,
		&state.MapID, &state.PosX, &state.PosY, &isAlive,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			http.Error(w, "personagem não encontrado", http.StatusNotFound)
			return
		}
		http.Error(w, "erro ao carregar personagem", http.StatusInternalServerError)
		return
	}

	if !isAlive {
		http.Error(w, "personagem caído no modo Sobrevivência", http.StatusForbidden)
		return
	}

	if !IsWalkable(state.PosX, state.PosY) {
		state.PosX, state.PosY = 10, 10
	}

	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("erro ao iniciar WebSocket: %v", err)
		return
	}

	h.serveClient(conn, state)
}

func (h *Hub) serveClient(conn *websocket.Conn, state PlayerState) {
	client := &Client{
		conn:  conn,
		state: state,
	}

	snapshot := h.register(client)
	log.Printf("[WS] %s (ID:%d) entrou no servidor %s em (%d, %d)", state.Name, state.CharacterID, state.RealmCode, state.PosX, state.PosY)

	_ = client.sendJSON(map[string]any{
		"type":    "welcome",
		"self":    state,
		"players": snapshot,
	})

	h.broadcast(state.RealmID, state.CharacterID, map[string]any{
		"type":   "player_joined",
		"player": state,
	})

	defer func() {
		finalState, removed := h.unregister(client)
		_ = conn.Close()
		if removed {
			h.savePosition(finalState)
			h.broadcast(finalState.RealmID, finalState.CharacterID, map[string]any{
				"type":         "player_left",
				"character_id": finalState.CharacterID,
			})
			log.Printf("[WS] %s (ID:%d) saiu do servidor %s na posição (%d, %d)", finalState.Name, finalState.CharacterID, finalState.RealmCode, finalState.PosX, finalState.PosY)
		}
	}()

	conn.SetReadLimit(2048)

	for {
		_, raw, err := conn.ReadMessage()
		if err != nil {
			return
		}

		var msg incomingMessage
		if err := json.Unmarshal(raw, &msg); err != nil {
			continue
		}

		switch msg.Type {
		case "move":
			h.handleMove(client, msg.DX, msg.DY)
		case "chat":
			h.handleChat(client, msg.Text)
		}
	}
}

func (h *Hub) register(client *Client) []PlayerState {
	h.mu.Lock()
	defer h.mu.Unlock()

	realmMap, ok := h.realms[client.state.RealmID]
	if !ok {
		realmMap = make(map[int64]*Client)
		h.realms[client.state.RealmID] = realmMap
	}

	if old, exists := realmMap[client.state.CharacterID]; exists {
		_ = old.conn.Close()
	}

	realmMap[client.state.CharacterID] = client

	players := make([]PlayerState, 0, len(realmMap))
	for _, c := range realmMap {
		players = append(players, c.state)
	}
	return players
}

func (h *Hub) unregister(client *Client) (PlayerState, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()

	realmMap, ok := h.realms[client.state.RealmID]
	if !ok {
		return client.state, false
	}

	current, exists := realmMap[client.state.CharacterID]
	if !exists || current != client {
		return client.state, false
	}

	finalState := client.state
	delete(realmMap, client.state.CharacterID)
	if len(realmMap) == 0 {
		delete(h.realms, client.state.RealmID)
	}
	return finalState, true
}

func (h *Hub) handleMove(client *Client, dx, dy int) {
	if absInt(dx)+absInt(dy) != 1 {
		return
	}

	h.mu.Lock()
	if time.Since(client.lastMove) < minMoveInterval {
		h.mu.Unlock()
		return
	}

	nx := client.state.PosX + dx
	ny := client.state.PosY + dy
	if !IsWalkable(nx, ny) {
		h.mu.Unlock()
		return
	}

	client.state.PosX = nx
	client.state.PosY = ny
	client.lastMove = time.Now()
	realmID := client.state.RealmID
	charID := client.state.CharacterID
	h.mu.Unlock()

	h.broadcast(realmID, 0, map[string]any{
		"type":         "player_moved",
		"character_id": charID,
		"pos_x":        nx,
		"pos_y":        ny,
	})
}

func (h *Hub) handleChat(client *Client, rawText string) {
	text := strings.TrimSpace(rawText)
	if text == "" {
		return
	}
	runes := []rune(text)
	if len(runes) > 200 {
		text = string(runes[:200])
	}

	h.mu.RLock()
	realmID := client.state.RealmID
	charID := client.state.CharacterID
	name := client.state.Name
	h.mu.RUnlock()

	h.broadcast(realmID, 0, map[string]any{
		"type":         "chat",
		"character_id": charID,
		"name":         name,
		"text":         text,
	})
}

func (h *Hub) broadcast(realmID int16, excludeCharID int64, payload any) {
	h.mu.RLock()
	realmMap := h.realms[realmID]
	targets := make([]*Client, 0, len(realmMap))
	for id, c := range realmMap {
		if excludeCharID != 0 && id == excludeCharID {
			continue
		}
		targets = append(targets, c)
	}
	h.mu.RUnlock()

	for _, target := range targets {
		_ = target.sendJSON(payload)
	}
}

func (h *Hub) savePosition(state PlayerState) {
	if h.db == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()

	_, err := h.db.Exec(
		ctx,
		`UPDATE characters SET pos_x = $1, pos_y = $2, map_id = $3 WHERE id = $4`,
		state.PosX, state.PosY, state.MapID, state.CharacterID,
	)
	if err != nil {
		log.Printf("[WS] erro ao guardar posição de %s (ID:%d): %v", state.Name, state.CharacterID, err)
	}
}

func absInt(v int) int {
	if v < 0 {
		return -v
	}
	return v
}
