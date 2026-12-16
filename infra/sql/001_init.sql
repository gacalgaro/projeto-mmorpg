-- Tabela de contas (partilhada entre o Site Web e o Cliente do Jogo)
CREATE TABLE IF NOT EXISTS accounts (
    id            BIGSERIAL PRIMARY KEY,
    email         VARCHAR(255) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Tabela de personagens (Tibia: grid X/Y | WoW: HP/MP/Nível | Skyrim: perícias por uso)
CREATE TABLE IF NOT EXISTS characters (
    id             BIGSERIAL PRIMARY KEY,
    account_id     BIGINT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    name           VARCHAR(32) NOT NULL UNIQUE,
    level          INT NOT NULL DEFAULT 1,
    xp             BIGINT NOT NULL DEFAULT 0,
    hp             INT NOT NULL DEFAULT 100,
    max_hp         INT NOT NULL DEFAULT 100,
    mp             INT NOT NULL DEFAULT 50,
    max_mp         INT NOT NULL DEFAULT 50,
    map_id         VARCHAR(64) NOT NULL DEFAULT 'starter_village',
    pos_x          INT NOT NULL DEFAULT 10,
    pos_y          INT NOT NULL DEFAULT 10,
    skill_sword_xp BIGINT NOT NULL DEFAULT 0,
    skill_magic_xp BIGINT NOT NULL DEFAULT 0,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_characters_account_id ON characters(account_id);
