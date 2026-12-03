-- SismoAlert schema migration 003: receiver link reported by the USB serial collector,
-- plus the single-row state of the administrator's manual general alert.
-- Written by POST /internal/v1/ingest/serial-status and POST /api/v1/manual-alert.
CREATE TABLE IF NOT EXISTS gateway_status (
  gateway_id VARCHAR(64) PRIMARY KEY,
  status VARCHAR(40) NOT NULL,
  port VARCHAR(40) NULL,
  source VARCHAR(20) NOT NULL,
  detail VARCHAR(255) NOT NULL,
  updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  FOREIGN KEY(gateway_id) REFERENCES gateways(id)
);

CREATE TABLE IF NOT EXISTS manual_alerts (
  sector_id VARCHAR(64) PRIMARY KEY,
  active BOOLEAN NOT NULL,
  event_id VARCHAR(64) NOT NULL,
  updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  FOREIGN KEY(sector_id) REFERENCES sectors(id)
);

INSERT IGNORE INTO schema_migrations(version) VALUES (3);
