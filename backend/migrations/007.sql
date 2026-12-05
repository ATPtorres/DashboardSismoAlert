-- Incident workflow and account activity used by the administrator console.
ALTER TABLE users ADD COLUMN last_login_at DATETIME(3) NULL;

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

INSERT IGNORE INTO schema_migrations(version) VALUES (7);
