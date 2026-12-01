CREATE TABLE IF NOT EXISTS attendants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  email TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'ATTENDANT',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT attendants_name_not_empty
    CHECK (btrim(name) <> ''),
  CONSTRAINT attendants_email_normalized
    CHECK (email <> '' AND email = lower(btrim(email))),
  CONSTRAINT attendants_password_hash_not_empty
    CHECK (btrim(password_hash) <> ''),
  CONSTRAINT attendants_role_valid
    CHECK (role IN ('ADMIN', 'ATTENDANT')),
  CONSTRAINT attendants_email_unique
    UNIQUE (email)
);

CREATE TABLE IF NOT EXISTS attendant_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  attendant_id UUID NOT NULL,
  token_hash TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT attendant_sessions_attendant_id_fkey
    FOREIGN KEY (attendant_id) REFERENCES attendants(id) ON DELETE CASCADE,
  CONSTRAINT attendant_sessions_token_hash_unique
    UNIQUE (token_hash)
);

CREATE INDEX IF NOT EXISTS attendant_sessions_attendant_id_idx
  ON attendant_sessions (attendant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS attendant_sessions_active_expiry_idx
  ON attendant_sessions (expires_at)
  WHERE revoked_at IS NULL;

ALTER TABLE tickets
  ADD COLUMN called_by_attendant_id UUID NULL
    REFERENCES attendants(id) ON DELETE RESTRICT,
  ADD COLUMN started_by_attendant_id UUID NULL
    REFERENCES attendants(id) ON DELETE RESTRICT,
  ADD COLUMN completed_by_attendant_id UUID NULL
    REFERENCES attendants(id) ON DELETE RESTRICT,
  ADD COLUMN no_show_by_attendant_id UUID NULL
    REFERENCES attendants(id) ON DELETE RESTRICT,
  ADD COLUMN called_at TIMESTAMPTZ NULL,
  ADD COLUMN started_at TIMESTAMPTZ NULL,
  ADD COLUMN completed_at TIMESTAMPTZ NULL,
  ADD COLUMN no_show_at TIMESTAMPTZ NULL;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM tickets
    WHERE status IN ('CALLED', 'IN_SERVICE')
    GROUP BY queue_id, service_date
    HAVING COUNT(*) > 1
  ) THEN
    RAISE EXCEPTION
      'Não é possível criar o índice de atendimento ativo: existem filas com múltiplos tickets CALLED ou IN_SERVICE';
  END IF;
END;
$$;

CREATE UNIQUE INDEX tickets_one_active_per_queue_day_idx
  ON tickets (queue_id, service_date)
  WHERE status IN ('CALLED', 'IN_SERVICE');