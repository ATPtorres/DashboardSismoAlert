-- Versioned administrative node locations. These values are server-side only
-- and are never written to the ESP32.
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
