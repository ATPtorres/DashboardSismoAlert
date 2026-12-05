-- SismoAlert schema migration 004: push notifications and delivery outbox.
-- Device tokens are never stored in clear text: token_hash is used for identity
-- and token_cipher is AES-256-GCM encrypted by the backend before insert.
-- FCM credentials and PUSH_TOKEN_KEY live in the environment, never in Git.

CREATE TABLE IF NOT EXISTS device_tokens (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  installation_id CHAR(36) NOT NULL,
  token_hash CHAR(64) NOT NULL,
  token_cipher VARBINARY(1024) NOT NULL,
  platform VARCHAR(16) NOT NULL DEFAULT 'android',
  app_version VARCHAR(32) NOT NULL DEFAULT '',
  created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  last_seen_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  revoked_at DATETIME(3) NULL,
  failure_count INT UNSIGNED NOT NULL DEFAULT 0,
  UNIQUE KEY uq_device_installation (installation_id),
  UNIQUE KEY uq_device_token_hash (token_hash),
  KEY idx_device_active (revoked_at, last_seen_at)
);

-- One authoritative state row.  It starts at NORMAL so the first observed
-- ALERTA is a real transition and the first observation after deployment does
-- not emit a notification by itself.
CREATE TABLE IF NOT EXISTS push_state (
  id TINYINT UNSIGNED PRIMARY KEY,
  estado ENUM('NORMAL','ALERTA') NOT NULL,
  updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3))
);

CREATE TABLE IF NOT EXISTS push_outbox (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  transition_key CHAR(64) NOT NULL,
  estado ENUM('NORMAL','ALERTA') NOT NULL,
  title VARCHAR(120) NOT NULL,
  body VARCHAR(300) NOT NULL,
  source VARCHAR(40) NOT NULL,
  `manual` BOOLEAN NOT NULL DEFAULT FALSE,
  created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  processed_at DATETIME(3) NULL,
  UNIQUE KEY uq_push_transition (transition_key),
  KEY idx_push_outbox_open (processed_at, id)
);

CREATE TABLE IF NOT EXISTS push_deliveries (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  outbox_id BIGINT UNSIGNED NOT NULL,
  device_token_id BIGINT UNSIGNED NOT NULL,
  status ENUM('PENDING','PROCESSING','RETRY','SENT','DEAD') NOT NULL DEFAULT 'PENDING',
  attempts INT UNSIGNED NOT NULL DEFAULT 0,
  available_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  locked_until DATETIME(3) NULL,
  last_http_status SMALLINT UNSIGNED NULL,
  last_error_code VARCHAR(64) NULL,
  created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  sent_at DATETIME(3) NULL,
  UNIQUE KEY uq_push_delivery (outbox_id, device_token_id),
  KEY idx_push_delivery_due (status, available_at, id),
  FOREIGN KEY (outbox_id) REFERENCES push_outbox(id) ON DELETE CASCADE,
  FOREIGN KEY (device_token_id) REFERENCES device_tokens(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS push_rate_limits (
  bucket CHAR(64) PRIMARY KEY,
  attempts INT UNSIGNED NOT NULL,
  expires_at DATETIME(3) NOT NULL,
  KEY idx_push_rate_expires (expires_at)
);

INSERT IGNORE INTO push_state(id, estado, updated_at) VALUES (1, 'NORMAL', UTC_TIMESTAMP(3));

INSERT IGNORE INTO schema_migrations(version) VALUES (4);
