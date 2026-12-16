package game

import (
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestIsWalkable(t *testing.T) {
	if !IsWalkable(10, 10) {
		t.Fatal("esperava que a praça central (10,10) fosse caminhável")
	}
	if IsWalkable(0, 10) {
		t.Fatal("esperava que a borda de água (0,10) bloqueasse movimento")
	}
	if IsWalkable(3, 3) {
		t.Fatal("esperava que a parede (3,3) bloqueasse movimento")
	}
	if IsWalkable(8, 8) {
		t.Fatal("esperava que a tocha (8,8) bloqueasse movimento")
	}
}

func TestRealmIsolationAndMovement(t *testing.T) {
	hub := NewHub(nil, "test-secret")

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		charID, _ := strconv.ParseInt(q.Get("char_id"), 10, 64)
		realmID64, _ := strconv.ParseInt(q.Get("realm_id"), 10, 16)
		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		hub.serveClient(conn, PlayerState{
			CharacterID: charID,
			Name:        q.Get("name"),
			RealmID:     int16(realmID64),
			RealmCode:   q.Get("realm_code"),
			Level:       1,
			HP:          100,
			MaxHP:       100,
			MP:          50,
			MaxMP:       50,
			MapID:       StarterMapID,
			PosX:        10,
			PosY:        10,
		})
	}))
	defer srv.Close()

	wsBase := strings.Replace(srv.URL, "http://", "ws://", 1)

	dial := func(query string) *websocket.Conn {
		t.Helper()
		c, _, err := websocket.DefaultDialer.Dial(wsBase+"?"+query, nil)
		if err != nil {
			t.Fatalf("erro ao ligar WS (%s): %v", query, err)
		}
		return c
	}

	readMsg := func(c *websocket.Conn) map[string]any {
		t.Helper()
		_ = c.SetReadDeadline(time.Now().Add(2 * time.Second))
		var msg map[string]any
		if err := c.ReadJSON(&msg); err != nil {
			t.Fatalf("erro ao ler JSON: %v", err)
		}
		return msg
	}

	c1 := dial("char_id=1&realm_id=1&realm_code=normal&name=Eldrin")
	defer c1.Close()
	if m := readMsg(c1); m["type"] != "welcome" {
		t.Fatalf("esperava welcome em c1, recebeu %v", m["type"])
	}

	c2 := dial("char_id=2&realm_id=1&realm_code=normal&name=Lyra")
	defer c2.Close()
	if m := readMsg(c2); m["type"] != "welcome" {
		t.Fatalf("esperava welcome em c2, recebeu %v", m["type"])
	}
	if m := readMsg(c1); m["type"] != "player_joined" {
		t.Fatalf("esperava player_joined em c1, recebeu %v", m["type"])
	}

	c3 := dial("char_id=3&realm_id=2&realm_code=survival&name=Thorin")
	defer c3.Close()
	if m := readMsg(c3); m["type"] != "welcome" {
		t.Fatalf("esperava welcome em c3, recebeu %v", m["type"])
	}

	if err := c1.WriteJSON(map[string]any{"type": "move", "dx": 0, "dy": -1}); err != nil {
		t.Fatalf("erro ao enviar move: %v", err)
	}

	m1 := readMsg(c1)
	m2 := readMsg(c2)
	if m1["type"] != "player_moved" || m2["type"] != "player_moved" {
		t.Fatalf("esperava player_moved em c1 e c2, recebeu %v e %v", m1["type"], m2["type"])
	}
	if int(m2["pos_x"].(float64)) != 10 || int(m2["pos_y"].(float64)) != 9 {
		t.Fatalf("posição inesperada em c2: (%v, %v)", m2["pos_x"], m2["pos_y"])
	}

	_ = c1.WriteJSON(map[string]any{"type": "move", "dx": 5, "dy": 0})
	_ = c1.WriteJSON(map[string]any{"type": "chat", "text": "Olá servidor Normal!"})

	chatMsg := readMsg(c2)
	if chatMsg["type"] != "chat" || chatMsg["text"] != "Olá servidor Normal!" {
		t.Fatalf("esperava chat após rejeitar teleporte ilegal, recebeu %v", chatMsg)
	}

	_ = c3.SetReadDeadline(time.Now().Add(150 * time.Millisecond))
	var leaked map[string]any
	if err := c3.ReadJSON(&leaked); err == nil {
		t.Fatalf("fuga entre realms detetada! c3 (survival) recebeu: %v", leaked)
	}
}
