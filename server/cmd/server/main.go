package main

import (
	"context"
	"fmt"
	"log"
	"net/http"
	"os"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/joho/godotenv"

	"projeto-mmorpg/server/internal/api"
	"projeto-mmorpg/server/internal/db"
	"projeto-mmorpg/server/internal/game"
)

func envOrDefault(key, fallback string) string {
	if val := os.Getenv(key); val != "" {
		return val
	}
	return fallback
}

func corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func main() {
	_ = godotenv.Load(".env", "../.env")

	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		user := envOrDefault("POSTGRES_USER", "mmorpg")
		pass := envOrDefault("POSTGRES_PASSWORD", "troque_esta_senha_local")
		host := envOrDefault("POSTGRES_HOST", "localhost")
		port := envOrDefault("POSTGRES_PORT", "5433")
		dbName := envOrDefault("POSTGRES_DB", "mmorpg")
		dsn = fmt.Sprintf("postgres://%s:%s@%s:%s/%s?sslmode=disable", user, pass, host, port, dbName)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		log.Fatalf("erro ao configurar ligação ao PostgreSQL: %v", err)
	}
	defer pool.Close()

	if err := pool.Ping(ctx); err != nil {
		log.Fatalf("não foi possível ligar ao PostgreSQL: %v", err)
	}

	if err := db.EnsureSchema(ctx, pool); err != nil {
		log.Fatalf("erro ao inicializar esquema da base de dados: %v", err)
	}

	jwtSecret := envOrDefault("JWT_SECRET", "troque_esta_chave_secreta_em_producao")
	port := os.Getenv("PORT")
	if port == "" {
		port = envOrDefault("SERVER_PORT", "8080")
	}

	handler := &api.Handler{
		DB:        pool,
		JWTSecret: jwtSecret,
	}
	hub := game.NewHub(pool, jwtSecret)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", handler.Health)
	mux.HandleFunc("GET /api/realms", handler.ListRealms)
	mux.HandleFunc("POST /api/register", handler.Register)
	mux.HandleFunc("POST /api/login", handler.Login)
	mux.HandleFunc("POST /api/characters", handler.CreateCharacter)
	mux.HandleFunc("GET /api/characters", handler.ListCharacters)
	mux.HandleFunc("GET /ws", hub.HandleWS)

	addr := ":" + port
	log.Printf("Servidor MMORPG (HTTP + WebSocket) ligado ao PostgreSQL em http://0.0.0.0%s", addr)
	if err := http.ListenAndServe(addr, corsMiddleware(mux)); err != nil {
		log.Fatalf("erro no servidor HTTP: %v", err)
	}
}
