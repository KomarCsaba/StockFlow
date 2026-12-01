-- 005: a felhasználói és üzleti események audit naplója
CREATE TABLE audit_events (
    id           BIGSERIAL PRIMARY KEY,
    user_id      BIGINT      REFERENCES users (id) ON DELETE SET NULL,
    event_type   TEXT        NOT NULL,
    entity_type  TEXT,
    entity_id    BIGINT,
    payload      JSONB       NOT NULL DEFAULT '{}'::jsonb,
    ip_address   INET,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX audit_events_entity_idx  ON audit_events (entity_type, entity_id, created_at DESC);
CREATE INDEX audit_events_user_idx    ON audit_events (user_id, created_at DESC);
CREATE INDEX audit_events_created_idx ON audit_events (created_at DESC);
