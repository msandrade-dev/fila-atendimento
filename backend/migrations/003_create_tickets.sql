CREATE TABLE IF NOT EXISTS tickets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  queue_id UUID NOT NULL,
  customer_name TEXT NOT NULL,
  service_date DATE NOT NULL,
  ticket_number INTEGER NOT NULL CHECK (ticket_number >= 1),
  status TEXT NOT NULL DEFAULT 'WAITING'
    CHECK (status IN ('WAITING', 'CALLED', 'IN_SERVICE', 'COMPLETED', 'CANCELLED', 'NO_SHOW')),
  token_hash TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  cancelled_at TIMESTAMPTZ NULL,
  CONSTRAINT tickets_customer_name_not_empty
    CHECK (customer_name <> '' AND customer_name = btrim(customer_name)),
  CONSTRAINT tickets_queue_date_number_unique
    UNIQUE (queue_id, service_date, ticket_number),
  CONSTRAINT tickets_token_hash_unique
    UNIQUE (token_hash),
  CONSTRAINT tickets_queue_id_fkey
    FOREIGN KEY (queue_id) REFERENCES queues(id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS tickets_queue_date_status_idx
  ON tickets (queue_id, service_date, status);

CREATE INDEX IF NOT EXISTS tickets_waiting_position_idx
  ON tickets (queue_id, service_date, ticket_number)
  WHERE status = 'WAITING';
