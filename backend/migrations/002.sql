-- SismoAlert schema migration 002: support bounded retention and event-history queries.
ALTER TABLE telemetry_summaries ADD INDEX idx_telemetry_ingested_at (ingested_at, id);
ALTER TABLE events ADD INDEX idx_events_gateway_origin_id (gateway_id, origin, id);
ALTER TABLE events ADD INDEX idx_events_ingested_at (ingested_at, id);
ALTER TABLE audit_logs ADD INDEX idx_audit_created_at (created_at, id);
ALTER TABLE login_attempts ADD INDEX idx_login_attempts_expires (expires_at);

INSERT IGNORE INTO schema_migrations(version) VALUES (2);
