-- Importar una sola vez desde phpMyAdmin.
-- Esquema inicial + índices de backend/migrations/002.sql + tablas de
-- backend/migrations/003.sql (estado serial/alerta manual), 004.sql (push),
-- 005.sql (índice de última telemetría), 006.sql (ubicaciones administrativas
-- de nodos) y 007.sql (incidentes y actividad de cuentas).
-- La referencia administrativa inicial de 008.sql se aplica después de crear el
-- administrador con `php backend/bin/admin.php bootstrap`.
CREATE DATABASE IF NOT EXISTS sismoalert CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE sismoalert;

CREATE TABLE IF NOT EXISTS schema_migrations (version INT PRIMARY KEY, applied_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)));
CREATE TABLE IF NOT EXISTS auth_lock (id INT PRIMARY KEY);
INSERT IGNORE INTO auth_lock VALUES (1);
CREATE TABLE IF NOT EXISTS sectors (id VARCHAR(64) PRIMARY KEY, name VARCHAR(120) NOT NULL, installation_verified BOOLEAN NOT NULL DEFAULT FALSE);
INSERT IGNORE INTO sectors VALUES ('S01', 'Sector de referencia — instalación no verificada', FALSE);
CREATE TABLE IF NOT EXISTS users (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, username VARCHAR(80) NOT NULL UNIQUE,
 password_hash VARCHAR(255) NOT NULL, role ENUM('USUARIO','ADMINISTRADOR') NOT NULL,
 active BOOLEAN NOT NULL DEFAULT TRUE, auth_version INT UNSIGNED NOT NULL DEFAULT 1,
 last_login_at DATETIME(3) NULL,
 created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3))
);
CREATE TABLE IF NOT EXISTS user_sector_access (user_id BIGINT UNSIGNED NOT NULL, sector_id VARCHAR(64) NOT NULL,
 PRIMARY KEY(user_id,sector_id), FOREIGN KEY(user_id) REFERENCES users(id), FOREIGN KEY(sector_id) REFERENCES sectors(id));
CREATE TABLE IF NOT EXISTS sessions (token_hash CHAR(64) PRIMARY KEY, user_id BIGINT UNSIGNED NOT NULL, auth_version INT UNSIGNED NOT NULL,
 expires_at DATETIME(3) NOT NULL, FOREIGN KEY(user_id) REFERENCES users(id), INDEX(expires_at));
CREATE TABLE IF NOT EXISTS login_attempts (bucket CHAR(64) PRIMARY KEY, attempts INT NOT NULL, expires_at DATETIME(3) NOT NULL, INDEX idx_login_attempts_expires(expires_at));
CREATE TABLE IF NOT EXISTS gateways (id VARCHAR(64) PRIMARY KEY, token_hash CHAR(64) NOT NULL UNIQUE, sector_id VARCHAR(64) NOT NULL,
 origin ENUM('REAL','SIMULATED') NOT NULL, active BOOLEAN NOT NULL DEFAULT TRUE, FOREIGN KEY(sector_id) REFERENCES sectors(id));
CREATE TABLE IF NOT EXISTS nodes (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, gateway_id VARCHAR(64) NOT NULL, public_id VARCHAR(64) NOT NULL,
 UNIQUE(gateway_id,public_id), FOREIGN KEY(gateway_id) REFERENCES gateways(id));
CREATE TABLE IF NOT EXISTS events (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, gateway_id VARCHAR(64) NOT NULL,
 node_id BIGINT UNSIGNED NOT NULL, node_boot_id VARCHAR(64) NOT NULL, event_id VARCHAR(64) NOT NULL,
 sequence BIGINT UNSIGNED NOT NULL, type VARCHAR(40) NOT NULL, origin ENUM('REAL','SIMULATED') NOT NULL,
 drill BOOLEAN NOT NULL, payload JSON NOT NULL, content_hash CHAR(64) NOT NULL,
 ingested_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
 UNIQUE(gateway_id,node_id,node_boot_id,event_id), INDEX(node_id,ingested_at,id), INDEX(type,ingested_at,id), INDEX idx_events_gateway_origin_id(gateway_id,origin,id), INDEX idx_events_ingested_at(ingested_at,id),
 FOREIGN KEY(gateway_id) REFERENCES gateways(id), FOREIGN KEY(node_id) REFERENCES nodes(id));
CREATE TABLE IF NOT EXISTS telemetry_summaries (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, node_id BIGINT UNSIGNED NOT NULL,
 node_boot_id VARCHAR(64) NOT NULL, sequence BIGINT UNSIGNED NOT NULL, payload JSON NOT NULL, content_hash CHAR(64) NOT NULL,
 ingested_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), UNIQUE(node_id,node_boot_id,sequence), INDEX idx_telemetry_ingested_at(ingested_at,id),
 INDEX idx_telemetry_node_id_id(node_id,id),
 FOREIGN KEY(node_id) REFERENCES nodes(id));
CREATE TABLE IF NOT EXISTS config_versions (sector_id VARCHAR(64) NOT NULL, version INT UNSIGNED NOT NULL, payload JSON NOT NULL,
 actor_id BIGINT UNSIGNED NOT NULL, created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
 PRIMARY KEY(sector_id,version), FOREIGN KEY(sector_id) REFERENCES sectors(id), FOREIGN KEY(actor_id) REFERENCES users(id));
CREATE TABLE IF NOT EXISTS audit_logs (id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, actor_id BIGINT UNSIGNED NULL,
 sector_id VARCHAR(64) NOT NULL, action VARCHAR(64) NOT NULL, resource VARCHAR(120) NOT NULL, outcome VARCHAR(40) NOT NULL,
 correlation_id CHAR(32) NOT NULL, created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), INDEX(sector_id,id), INDEX idx_audit_created_at(created_at,id));
-- Estado de conexión del receptor por USB serial y alerta general manual
-- (migraciones backend/migrations/003.sql).
CREATE TABLE IF NOT EXISTS gateway_status (
 gateway_id VARCHAR(64) PRIMARY KEY, status VARCHAR(40) NOT NULL, port VARCHAR(40) NULL,
 source VARCHAR(20) NOT NULL, detail VARCHAR(255) NOT NULL,
 updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), FOREIGN KEY(gateway_id) REFERENCES gateways(id));
CREATE TABLE IF NOT EXISTS manual_alerts (
 sector_id VARCHAR(64) PRIMARY KEY, active BOOLEAN NOT NULL, event_id VARCHAR(64) NOT NULL,
 updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), FOREIGN KEY(sector_id) REFERENCES sectors(id));
INSERT IGNORE INTO schema_migrations(version) VALUES (1),(2),(3);
-- Notificaciones push y outbox de entrega (backend/migrations/004.sql).
CREATE TABLE IF NOT EXISTS device_tokens (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, installation_id CHAR(36) NOT NULL,
 token_hash CHAR(64) NOT NULL, token_cipher VARBINARY(1024) NOT NULL,
 platform VARCHAR(16) NOT NULL DEFAULT 'android', app_version VARCHAR(32) NOT NULL DEFAULT '',
 created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
 last_seen_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), revoked_at DATETIME(3) NULL,
 failure_count INT UNSIGNED NOT NULL DEFAULT 0, UNIQUE KEY uq_device_installation(installation_id),
 UNIQUE KEY uq_device_token_hash(token_hash), KEY idx_device_active(revoked_at,last_seen_at));
CREATE TABLE IF NOT EXISTS push_state (
 id TINYINT UNSIGNED PRIMARY KEY, estado ENUM('NORMAL','ALERTA') NOT NULL,
 updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)));
CREATE TABLE IF NOT EXISTS push_outbox (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, transition_key CHAR(64) NOT NULL,
 estado ENUM('NORMAL','ALERTA') NOT NULL, title VARCHAR(120) NOT NULL, body VARCHAR(300) NOT NULL,
 source VARCHAR(40) NOT NULL, `manual` BOOLEAN NOT NULL DEFAULT FALSE,
 created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), processed_at DATETIME(3) NULL,
 UNIQUE KEY uq_push_transition(transition_key), KEY idx_push_outbox_open(processed_at,id));
CREATE TABLE IF NOT EXISTS push_deliveries (
 id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY, outbox_id BIGINT UNSIGNED NOT NULL,
 device_token_id BIGINT UNSIGNED NOT NULL,
 status ENUM('PENDING','PROCESSING','RETRY','SENT','DEAD') NOT NULL DEFAULT 'PENDING',
 attempts INT UNSIGNED NOT NULL DEFAULT 0,
 available_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), locked_until DATETIME(3) NULL,
 last_http_status SMALLINT UNSIGNED NULL, last_error_code VARCHAR(64) NULL,
 created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
 updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)), sent_at DATETIME(3) NULL,
 UNIQUE KEY uq_push_delivery(outbox_id,device_token_id), KEY idx_push_delivery_due(status,available_at,id),
 FOREIGN KEY(outbox_id) REFERENCES push_outbox(id) ON DELETE CASCADE,
 FOREIGN KEY(device_token_id) REFERENCES device_tokens(id) ON DELETE CASCADE);
CREATE TABLE IF NOT EXISTS push_rate_limits (
 bucket CHAR(64) PRIMARY KEY, attempts INT UNSIGNED NOT NULL, expires_at DATETIME(3) NOT NULL,
 KEY idx_push_rate_expires(expires_at));
INSERT IGNORE INTO push_state(id,estado,updated_at) VALUES (1,'NORMAL',UTC_TIMESTAMP(3));
INSERT IGNORE INTO schema_migrations(version) VALUES (4);
CREATE TABLE IF NOT EXISTS node_location_versions (
  node_id BIGINT UNSIGNED NOT NULL,
  version INT UNSIGNED NOT NULL,
  latitude DECIMAL(10,7) NOT NULL,
  longitude DECIMAL(10,7) NOT NULL,
  radius_m DECIMAL(10,2) NULL,
  physical_installation_verified BOOLEAN NOT NULL DEFAULT FALSE,
  actor_id BIGINT UNSIGNED NOT NULL,
  created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  PRIMARY KEY(node_id,version),
  FOREIGN KEY(node_id) REFERENCES nodes(id),
  FOREIGN KEY(actor_id) REFERENCES users(id)
);
INSERT IGNORE INTO schema_migrations(version) VALUES (6);

-- Migración 007: flujo de incidentes y actividad de cuentas usado por la consola
-- de administración (versión 7 de schema_migrations).
CREATE TABLE IF NOT EXISTS incident_cases (
  event_id BIGINT UNSIGNED PRIMARY KEY,
  sector_id VARCHAR(64) NOT NULL,
  status ENUM('PENDING','ACKNOWLEDGED','IN_PROGRESS','RESOLVED') NOT NULL DEFAULT 'PENDING',
  assignee_id BIGINT UNSIGNED NULL,
  updated_by BIGINT UNSIGNED NULL,
  created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  updated_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  resolved_at DATETIME(3) NULL,
  INDEX(sector_id,status,event_id),
  FOREIGN KEY(event_id) REFERENCES events(id) ON DELETE CASCADE,
  FOREIGN KEY(sector_id) REFERENCES sectors(id),
  FOREIGN KEY(assignee_id) REFERENCES users(id),
  FOREIGN KEY(updated_by) REFERENCES users(id)
);

CREATE TABLE IF NOT EXISTS incident_activity (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  event_id BIGINT UNSIGNED NOT NULL,
  sector_id VARCHAR(64) NOT NULL,
  actor_id BIGINT UNSIGNED NOT NULL,
  action ENUM('STATUS_CHANGE','ASSIGNMENT_CHANGE','NOTE','UPDATE') NOT NULL,
  previous_status ENUM('PENDING','ACKNOWLEDGED','IN_PROGRESS','RESOLVED') NULL,
  status ENUM('PENDING','ACKNOWLEDGED','IN_PROGRESS','RESOLVED') NOT NULL,
  previous_assignee_id BIGINT UNSIGNED NULL,
  assignee_id BIGINT UNSIGNED NULL,
  note TEXT NULL,
  created_at DATETIME(3) NOT NULL DEFAULT (UTC_TIMESTAMP(3)),
  INDEX(event_id,id),
  INDEX(sector_id,id),
  FOREIGN KEY(event_id) REFERENCES events(id) ON DELETE CASCADE,
  FOREIGN KEY(sector_id) REFERENCES sectors(id),
  FOREIGN KEY(actor_id) REFERENCES users(id),
  FOREIGN KEY(previous_assignee_id) REFERENCES users(id),
  FOREIGN KEY(assignee_id) REFERENCES users(id)
);

-- La 005 solo añadía idx_telemetry_node_id_id, ya incluido en la definición de
-- telemetry_summaries; se marca como aplicada para instalaciones nuevas.
INSERT IGNORE INTO schema_migrations(version) VALUES (5),(7);
