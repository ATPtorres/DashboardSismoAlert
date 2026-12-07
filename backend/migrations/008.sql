-- Referencia administrativa del nodo REAL (sede ULAT).
-- Se guarda solo en el servidor: no escribe firmware, NVS, protocolo, USB ni APK.
-- https://maps.app.goo.gl/pvrog4UiDsXEDX3u9 -> -17.3976181, -66.1495058
-- Solo se siembra si ya existe un administrador y el nodo aún no tiene versión,
-- para no sobrescribir una ubicación configurada desde el Dashboard.
INSERT INTO node_location_versions
  (node_id, version, latitude, longitude, radius_m, physical_installation_verified, actor_id)
SELECT n.id, 1, -17.3976181, -66.1495058, 100.00, FALSE,
       (SELECT u.id FROM users u WHERE u.role='ADMINISTRADOR' ORDER BY u.id LIMIT 1)
FROM nodes n JOIN gateways g ON g.id=n.gateway_id
WHERE g.origin='REAL' AND g.active=1
  AND EXISTS (SELECT 1 FROM users u WHERE u.role='ADMINISTRADOR')
  AND NOT EXISTS (SELECT 1 FROM node_location_versions v WHERE v.node_id=n.id);

INSERT IGNORE INTO schema_migrations(version) VALUES (8);
