-- SismoAlert schema migration 005: fast latest-telemetry lookups.
-- publicStatus() and publicState() ask for the most recent summary of a node.
-- The existing unique key (node_id, node_boot_id, sequence) cannot satisfy
-- "ORDER BY id DESC LIMIT 1" per node, so MySQL scanned and sorted ~30k rows on
-- every request. This covering index keeps the lookup to a single index seek.

ALTER TABLE telemetry_summaries ADD INDEX idx_telemetry_node_id_id (node_id, id);

INSERT IGNORE INTO schema_migrations(version) VALUES (5);
