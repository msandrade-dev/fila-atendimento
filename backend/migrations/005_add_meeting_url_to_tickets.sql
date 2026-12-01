ALTER TABLE tickets
  ADD COLUMN meeting_url TEXT NULL,
  ADD COLUMN meeting_url_updated_at TIMESTAMPTZ NULL,
  ADD COLUMN meeting_url_updated_by UUID NULL
    REFERENCES attendants(id) ON DELETE RESTRICT,
  ADD CONSTRAINT tickets_meeting_link_audit_consistent
    CHECK (
      (
        meeting_url IS NULL
        AND meeting_url_updated_at IS NULL
        AND meeting_url_updated_by IS NULL
      )
      OR
      (
        meeting_url IS NOT NULL
        AND meeting_url_updated_at IS NOT NULL
        AND meeting_url_updated_by IS NOT NULL
      )
    );
