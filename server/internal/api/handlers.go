package api

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"projeto-mmorpg/server/internal/auth"
)

type Handler struct {
	DB        *pgxpool.Pool
	JWTSecret string
}

type authRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

type createCharacterRequest struct {
	Name      string `json:"name"`
	RealmCode string `json:"realm_code"`
}

type RealmResponse struct {
	ID          int16  `json:"id"`
	Code        string `json:"code"`
	Name        string `json:"name"`
	Description string `json:"description"`
	PvPEnabled  bool   `json:"pvp_enabled"`
	Permadeath  bool   `json:"permadeath"`
	DuelEnabled bool   `json:"duel_enabled"`
}

type CharacterResponse struct {
	ID           int64      `json:"id"`
	RealmCode    string     `json:"realm_code"`
	RealmName    string     `json:"realm_name"`
	Name         string     `json:"name"`
	Level        int        `json:"level"`
	XP           int64      `json:"xp"`
	HP           int        `json:"hp"`
	MaxHP        int        `json:"max_hp"`
	MP           int        `json:"mp"`
	MaxMP        int        `json:"max_mp"`
	Gold         int64      `json:"gold"`
	IsAlive      bool       `json:"is_alive"`
	DiedAt       *time.Time `json:"died_at,omitempty"`
	MapID        string     `json:"map_id"`
	PosX         int        `json:"pos_x"`
	PosY         int        `json:"pos_y"`
	SkillSwordXP int64      `json:"skill_sword_xp"`
	SkillMagicXP int64      `json:"skill_magic_xp"`
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func writeError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}

func (h *Handler) Health(w http.ResponseWriter, r *http.Request) {
	if err := h.DB.Ping(r.Context()); err != nil {
		writeError(w, http.StatusServiceUnavailable, "base de dados indisponível")
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{
		"status":   "ok",
		"database": "connected",
	})
}

func (h *Handler) ListRealms(w http.ResponseWriter, r *http.Request) {
	rows, err := h.DB.Query(
		r.Context(),
		`SELECT id, code, name, description, pvp_enabled, permadeath, duel_enabled
		 FROM realms
		 ORDER BY id ASC`,
	)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "erro ao listar servidores")
		return
	}
	defer rows.Close()

	realms := make([]RealmResponse, 0)
	for rows.Next() {
		var rl RealmResponse
		if err := rows.Scan(
			&rl.ID, &rl.Code, &rl.Name, &rl.Description,
			&rl.PvPEnabled, &rl.Permadeath, &rl.DuelEnabled,
		); err != nil {
			writeError(w, http.StatusInternalServerError, "erro ao ler servidor")
			return
		}
		realms = append(realms, rl)
	}
	if err := rows.Err(); err != nil {
		writeError(w, http.StatusInternalServerError, "erro na consulta de servidores")
		return
	}

	writeJSON(w, http.StatusOK, realms)
}

func (h *Handler) Register(w http.ResponseWriter, r *http.Request) {
	var req authRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, http.StatusBadRequest, "JSON inválido")
		return
	}

	email := strings.ToLower(strings.TrimSpace(req.Email))
	if !strings.Contains(email, "@") || len(email) < 5 {
		writeError(w, http.StatusBadRequest, "e-mail inválido")
		return
	}
	if len(req.Password) < 6 {
		writeError(w, http.StatusBadRequest, "a senha deve ter pelo menos 6 caracteres")
		return
	}

	hash, err := auth.HashPassword(req.Password)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "erro ao proteger a senha")
		return
	}

	var id int64
	err = h.DB.QueryRow(
		r.Context(),
		`INSERT INTO accounts (email, password_hash) VALUES ($1, $2) RETURNING id`,
		email, hash,
	).Scan(&id)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			writeError(w, http.StatusConflict, "este e-mail já está cadastrado")
			return
		}
		writeError(w, http.StatusInternalServerError, "erro ao criar conta")
		return
	}

	writeJSON(w, http.StatusCreated, map[string]any{
		"id":    id,
		"email": email,
	})
}

func (h *Handler) Login(w http.ResponseWriter, r *http.Request) {
	var req authRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, http.StatusBadRequest, "JSON inválido")
		return
	}

	email := strings.ToLower(strings.TrimSpace(req.Email))

	var accountID int64
	var passwordHash string
	err := h.DB.QueryRow(
		r.Context(),
		`SELECT id, password_hash FROM accounts WHERE email = $1`,
		email,
	).Scan(&accountID, &passwordHash)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			writeError(w, http.StatusUnauthorized, "credenciais inválidas")
			return
		}
		writeError(w, http.StatusInternalServerError, "erro ao validar conta")
		return
	}

	if !auth.CheckPassword(passwordHash, req.Password) {
		writeError(w, http.StatusUnauthorized, "credenciais inválidas")
		return
	}

	token, err := auth.GenerateToken(accountID, email, h.JWTSecret)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "erro ao gerar token")
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"token":      token,
		"account_id": accountID,
		"email":      email,
	})
}

func (h *Handler) authenticate(r *http.Request) (*auth.Claims, error) {
	header := r.Header.Get("Authorization")
	if !strings.HasPrefix(header, "Bearer ") {
		return nil, errors.New("cabeçalho Authorization ausente")
	}
	tokenStr := strings.TrimSpace(strings.TrimPrefix(header, "Bearer "))
	return auth.ParseToken(tokenStr, h.JWTSecret)
}

func (h *Handler) CreateCharacter(w http.ResponseWriter, r *http.Request) {
	claims, err := h.authenticate(r)
	if err != nil {
		writeError(w, http.StatusUnauthorized, "sessão inválida ou expirada")
		return
	}

	var req createCharacterRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeError(w, http.StatusBadRequest, "JSON inválido")
		return
	}

	name := strings.TrimSpace(req.Name)
	if len(name) < 3 || len(name) > 32 {
		writeError(w, http.StatusBadRequest, "o nome do personagem deve ter entre 3 e 32 caracteres")
		return
	}

	realmCode := strings.ToLower(strings.TrimSpace(req.RealmCode))
	if realmCode == "" {
		writeError(w, http.StatusBadRequest, "informe o servidor (realm_code: 'normal' ou 'survival')")
		return
	}

	var realmID int16
	var realmName string
	err = h.DB.QueryRow(
		r.Context(),
		`SELECT id, name FROM realms WHERE code = $1`,
		realmCode,
	).Scan(&realmID, &realmName)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			writeError(w, http.StatusBadRequest, "servidor inválido: use 'normal' ou 'survival'")
			return
		}
		writeError(w, http.StatusInternalServerError, "erro ao validar servidor")
		return
	}

	var c CharacterResponse
	c.RealmCode = realmCode
	c.RealmName = realmName

	err = h.DB.QueryRow(
		r.Context(),
		`INSERT INTO characters (account_id, realm_id, name)
		 VALUES ($1, $2, $3)
		 RETURNING id, name, level, xp, hp, max_hp, mp, max_mp, gold, is_alive, died_at, map_id, pos_x, pos_y, skill_sword_xp, skill_magic_xp`,
		claims.AccountID, realmID, name,
	).Scan(
		&c.ID, &c.Name, &c.Level, &c.XP,
		&c.HP, &c.MaxHP, &c.MP, &c.MaxMP,
		&c.Gold, &c.IsAlive, &c.DiedAt,
		&c.MapID, &c.PosX, &c.PosY,
		&c.SkillSwordXP, &c.SkillMagicXP,
	)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			writeError(w, http.StatusConflict, "já existe um personagem com esse nome neste servidor")
			return
		}
		writeError(w, http.StatusInternalServerError, "erro ao criar personagem")
		return
	}

	writeJSON(w, http.StatusCreated, c)
}

func (h *Handler) ListCharacters(w http.ResponseWriter, r *http.Request) {
	claims, err := h.authenticate(r)
	if err != nil {
		writeError(w, http.StatusUnauthorized, "sessão inválida ou expirada")
		return
	}

	rows, err := h.DB.Query(
		r.Context(),
		`SELECT c.id, r.code, r.name, c.name, c.level, c.xp, c.hp, c.max_hp, c.mp, c.max_mp,
		        c.gold, c.is_alive, c.died_at, c.map_id, c.pos_x, c.pos_y, c.skill_sword_xp, c.skill_magic_xp
		 FROM characters c
		 JOIN realms r ON r.id = c.realm_id
		 WHERE c.account_id = $1
		 ORDER BY c.id ASC`,
		claims.AccountID,
	)
	if err != nil {
		writeError(w, http.StatusInternalServerError, "erro ao carregar personagens")
		return
	}
	defer rows.Close()

	chars := make([]CharacterResponse, 0)
	for rows.Next() {
		var c CharacterResponse
		if err := rows.Scan(
			&c.ID, &c.RealmCode, &c.RealmName, &c.Name, &c.Level, &c.XP,
			&c.HP, &c.MaxHP, &c.MP, &c.MaxMP,
			&c.Gold, &c.IsAlive, &c.DiedAt,
			&c.MapID, &c.PosX, &c.PosY,
			&c.SkillSwordXP, &c.SkillMagicXP,
		); err != nil {
			writeError(w, http.StatusInternalServerError, "erro ao ler personagem")
			return
		}
		chars = append(chars, c)
	}
	if err := rows.Err(); err != nil {
		writeError(w, http.StatusInternalServerError, "erro na consulta de personagens")
		return
	}

	writeJSON(w, http.StatusOK, chars)
}
