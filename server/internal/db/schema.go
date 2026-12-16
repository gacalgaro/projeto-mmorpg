package db

import (
	"context"

	"github.com/jackc/pgx/v5/pgxpool"
)

const bootstrapSQL = `
CREATE TABLE IF NOT EXISTS accounts (
    id            BIGSERIAL PRIMARY KEY,
    email         VARCHAR(255) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS realms (
    id           SMALLSERIAL PRIMARY KEY,
    code         VARCHAR(32) NOT NULL UNIQUE,
    name         VARCHAR(64) NOT NULL,
    description  TEXT NOT NULL,
    pvp_enabled  BOOLEAN NOT NULL DEFAULT FALSE,
    permadeath   BOOLEAN NOT NULL DEFAULT FALSE,
    duel_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO realms (code, name, description, pvp_enabled, permadeath, duel_enabled)
VALUES
    ('normal', 'Normal (PvP Aberto)', 'Combate livre entre jogadores. Ao morrer, perde parte da XP e itens, mas mantém o personagem.', TRUE, FALSE, TRUE),
    ('survival', 'Sobrevivência (Hardcore)', 'Morte permanente do personagem. Sem PvP aberto; combates entre jogadores apenas em Duelo seguro.', FALSE, TRUE, TRUE)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS characters (
    id             BIGSERIAL PRIMARY KEY,
    account_id     BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    realm_id       SMALLINT NOT NULL REFERENCES realms(id),
    name           VARCHAR(32) NOT NULL,
    level          INT NOT NULL DEFAULT 1,
    xp             BIGINT NOT NULL DEFAULT 0,
    hp             INT NOT NULL DEFAULT 100,
    max_hp         INT NOT NULL DEFAULT 100,
    mp             INT NOT NULL DEFAULT 50,
    max_mp         INT NOT NULL DEFAULT 50,
    gold           BIGINT NOT NULL DEFAULT 0,
    is_alive       BOOLEAN NOT NULL DEFAULT TRUE,
    died_at        TIMESTAMPTZ,
    map_id         VARCHAR(64) NOT NULL DEFAULT 'starter_village',
    pos_x          INT NOT NULL DEFAULT 10,
    pos_y          INT NOT NULL DEFAULT 10,
    skill_sword_xp BIGINT NOT NULL DEFAULT 0,
    skill_magic_xp BIGINT NOT NULL DEFAULT 0,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_characters_account_id ON characters(account_id);
CREATE INDEX IF NOT EXISTS idx_characters_realm_id ON characters(realm_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_characters_realm_name ON characters (realm_id, LOWER(name));
`

func EnsureSchema(ctx context.Context, pool *pgxpool.Pool) error {
	_, err := pool.Exec(ctx, bootstrapSQL)
	return err
}
