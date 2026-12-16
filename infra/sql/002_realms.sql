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

ALTER TABLE characters
    ADD COLUMN IF NOT EXISTS realm_id SMALLINT REFERENCES realms(id),
    ADD COLUMN IF NOT EXISTS is_alive BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS died_at  TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS gold     BIGINT NOT NULL DEFAULT 0;

UPDATE characters
SET realm_id = (SELECT id FROM realms WHERE code = 'normal')
WHERE realm_id IS NULL;

ALTER TABLE characters
    ALTER COLUMN realm_id SET NOT NULL;

ALTER TABLE characters
    DROP CONSTRAINT IF EXISTS characters_name_key;

CREATE UNIQUE INDEX IF NOT EXISTS idx_characters_realm_name
    ON characters (realm_id, LOWER(name));

CREATE INDEX IF NOT EXISTS idx_characters_realm_id
    ON characters (realm_id);
