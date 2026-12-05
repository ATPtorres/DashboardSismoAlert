# API implementada · esquema 1

Mismo origen HTTPS. APP_ORIGIN define Host y Origin exactos. Sin CORS abierto. JSON UTF-8, no-store; errores `{ "error": { "code": "...", "message": "..." } }`. IDs MySQL como cadenas; secuencias/tiempos de dispositivo enteros no negativos ≤2^53−1. Cuerpo máximo 64 KiB. PHP no confía en roles enviados por el navegador.

## Acceso humano

- `GET /api/v1/public/state`: resumen público sin lecturas privadas, disponibilidad de API/BD y demoEnabled. No expone coordenadas ni diagnóstico.
- `GET /api/public/status`: estado operativo agregado (`NORMAL`, `ALERTA`, `REFERENCIA`, `ERROR_SENSOR`, `SIN_ENLACE` o `DESCONOCIDO`) más `source` (`TELEMETRY`, `MANUAL` o `UNKNOWN`), `receivedAtUtc`, `ageMs`, `linkState` y `staleAfterMs`. `receivedAtUtc` corresponde a la muestra cuando la fuente es `TELEMETRY` y a la actualización administrativa cuando es `MANUAL`; `ageMs` y `linkState` siempre describen la telemetría subyacente, no la vigencia de la alerta manual. Un estado no reconocido se devuelve como `DESCONOCIDO`, nunca como `NORMAL`; `ALERTA` también representa la alerta general manual. Sin cookies, sin sector, sin coordenadas y sin datos de nodo. El consumidor debe tratar datos antiguos o una pérdida de conexión como estado no confirmado.
- `POST /api/public/push/token`: registro anónimo de instalación/token FCM. Cuerpo `{installationId,token,platform,appVersion}`; UUID v4, límites por IP/instalación y tope global. El token se guarda cifrado AES-256-GCM y solo se indexa su SHA-256. Responde `{"registered":true}`. No guarda usuario, sector ni ubicación.
- `POST /api/public/push/token/revoke`: `{installationId,token}`; borra el token y sus entregas pendientes. Idempotente; responde `{"revoked":true}`.
- `POST /api/public/push/test`: `{installationId}`; encola una notificación de prueba dirigida solo a esa instalación. Responde HTTP 202 con `testId`; el mensaje está marcado como prueba y no modifica el estado autoritativo. Límites por IP e instalación; requiere un token registrado y FCM configurado.
- WebSocket `WSS /ws` (servicio separado `ws/`): solo primer plano, mensajes `{type:"status",estado,receivedAt}` o `{type:"status-unavailable",receivedAt}`. No sustituye el sondeo. Ver [push y WebSocket](push-websocket.md).
- `POST /api/v1/session`: `{username,password}`. Origin requerido, HTTPS, máximo diez intentos por IP/5 min. Devuelve user y csrfToken. Cookie `__Host-sismo_session`, Secure, HttpOnly, SameSite=Strict, 8 horas; DB solo conserva SHA-256 del token criptográfico aleatorio de 256 bits.
- `GET /api/v1/me`: cuenta efectiva y csrfToken. `DELETE /api/v1/session`: revoca la sesión.
- `POST /api/v1/me/password`: `{currentPassword,password}`; mínimo 12 bytes/máximo 128, Argon2id 64 MiB/3 iteraciones. Revoca todas las sesiones de la cuenta.
- `GET /api/v1/state`: proyección de telemetría REAL más reciente por nodo de los sectores autorizados, caducidad calculada desde la ingesta, eventos guardados y avisos informativos por sector. Los últimos 100 eventos incluyen `storageId`, `gatewayId`, `sectorId` e `ingestedAt` (hora UTC de recepción de MySQL). Añade `serialConnection`, `manualAlert` y, si está configurada, `configuredLocation` versionada; las coordenadas solo aparecen en este estado autenticado y con alcance de sector.

Todas las mutaciones humanas requieren Origin; salvo login, también cookie válida y `X-CSRF-Token`. Sesiones se revocan al cambiar permisos, contraseña o estado. API/BD caídas fallan cerrado; nunca se conserva autorización en una caché del cliente.

## Administración

| Ruta | Entrada / resultado |
| --- | --- |
| GET `/api/v1/info` | Capacidades del software; receptor SismoAlert Integral V3 integrado mediante recolector XAMPP; sin comandos de hardware |
| GET `/api/v1/users` | Hasta 500 cuentas cuyo alcance está íntegramente incluido en el del actor; incluye último acceso y cantidad de sesiones activas |
| POST `/api/v1/users` | username, password, role, sectors[]; sin registro abierto |
| PATCH `/api/v1/users/{id}` | role, active booleano, sectors[]; sin sectores ajenos; mutex transaccional para último administrador |
| DELETE `/api/v1/users/{id}/sessions` | Revoca todas las sesiones vigentes de una cuenta dentro del alcance del administrador; la auto-revocación también termina la sesión actual |
| GET `/api/v1/incidents?sectorId=S01&origin=REAL&status=PENDING&cursor=&limit=20` | Anomalías persistidas no simuladas como simulacros; filtro opcional por origen/estado, orden reciente y páginas de hasta 50. Los incidentes sin cambios tienen estado PENDING |
| GET `/api/v1/incidents/{storageId}/activity?sectorId=S01` | Cronología de recepción y cambios de estado, responsable y notas |
| PATCH `/api/v1/incidents/{storageId}` | `{status?,assigneeId?,note?}`; estados PENDING, ACKNOWLEDGED, IN_PROGRESS, RESOLVED. Responsable debe ser una cuenta activa del sector. Cada cambio queda en actividad y auditoría |
| GET `/api/v1/config?sectorId=S01` | version, desired.notice, appliedToHardware=false |
| PATCH `/api/v1/config` | sectorId, expectedVersion, notice (≤1000 bytes); conflicto 409, histórico atómico |
| GET `/api/v1/node-locations?sectorId=S01` | Hasta 100 nodos REAL dentro del sector; ubicación/version actual o null |
| PATCH `/api/v1/node-locations` | sectorId, gatewayId, nodeId, expectedVersion, latitude, longitude, radiusM opcional/null, physicalInstallationVerified booleano; identifica el nodo por gateway+nodo y crea versión auditada. Siempre `appliedToHardware=false` |
| GET `/api/v1/events?sectorId=S01&origin=REAL&type=ANOMALIA&from=2026-01-01&to=2026-01-31&cursor=0&limit=20` | Filtros opcionales por tipo y fecha de ingesta (inclusive); máximo 50, total, nextCursor, lastCursor y cursorDiscontinuity |
| GET `/api/v1/export/events.csv` o `.json` | Mismos filtros/paginación; exporta una página, no todo el histórico |
| GET `/api/v1/audit?sectorId=S01&actorId=1&action=LOGIN&from=2026-01-01&to=2026-01-31&cursor=0&limit=50` | Filtros opcionales por cuenta, acción y fechas UTC inclusivas; páginas de hasta 100 acciones con cuenta, recurso y tiempo SERVER_UTC |
| POST `/api/v1/manual-alert` | Solo ADMINISTRADOR con CSRF y sector autorizado. Acción manual: `{action,sectorId,mode:"MANUAL",currentPassword}`; exige contraseña actual. Timeout web: `{action:"ACTIVAR",sectorId,mode:"AUTOMATIC",nodeId,eventStorageId,eventId}`; no recibe contraseña y solo se acepta si ese evento REAL sigue siendo la última transición de detección y la última muestra (≤2,5 s) sigue en ALERTA con enlace/sensor disponibles. Transiciones serializadas por sector e idempotentes |
| `/api/v1/commands...` | 501 CAPABILITY_UNAVAILABLE tras comprobar permisos |
| GET `/api/estado` | 501 LEGACY_UNAVAILABLE, no se inventan campos ni se filtra diagnóstico |

Roles: USUARIO y ADMINISTRADOR. Un administrador solo gestiona cuentas cuyo alcance completo está dentro del suyo; tampoco puede asignar sectores adicionales. Configuración es un aviso informativo, no parámetros de calibración ni una orden de evacuación.

La migración `006.sql` crea `node_location_versions`; `007.sql` añade seguimiento de incidentes y la fecha del último acceso. El valor administrativo de ubicación se muestra a usuarios del sector autorizado, se guarda por versión con actor y auditoría, y no cambia el firmware, NVS ni coordenadas emitidas por el receptor. La vista pública `/api/v1/public/state` y `/api/public/status` no exponen estas coordenadas.

El seguimiento de incidentes se limita a anomalías persistidas. Las notas son texto plano de hasta 2000 bytes. El ACK de un operador es distinto del ACK ESP-NOW y no acredita que el buzzer actuó, que alguien recibió un push ni que el edificio esté seguro. Los registros son auditables; la cobertura de eventos de origen sigue siendo `NOT_GUARANTEED`.

CSV neutraliza fórmulas en texto y conserva negativos numéricos; incluye origen, simulacro, bootId, secuencia, tiempo, coordenadas/unidades, perfil y advertencia de cobertura parcial. JSON conserva snapshot y calidad de tiempo. La página siguiente se solicita con nextCursor; CSV lo devuelve en X-Next-Cursor. Filtros type/from/to se aplican también a exportaciones. Las fechas from/to son días UTC inclusivos y consultan ingested_at (UTC del servidor), no el instante físico del movimiento. Si un cursor desapareció por retención, cursorDiscontinuity=true. No se promete registro completo del sensor.

## Identidad de dispositivo

Aprovisionamiento local, token propio aleatorio de 32 bytes hex por gateway y alcance limitado a sector/nodos registrados. Guardar el token fuera del repositorio; en DB solo se guarda su hash. Rotación con `backend/bin/admin.php provision-device ...`. No usar credenciales MySQL ni sesión humana como credencial de dispositivo. No enviar tokens a JavaScript.

`POST /internal/v1/ingest/events`, Authorization: Bearer TOKEN:

```json
{"schemaVersion":1,"items":[{"id":"event-1","nodeId":"1","nodeBootId":"boot-1","sequence":1,"type":"ANOMALIA","origin":"SIMULATED","drill":false,"receivedAtGatewayUptimeMs":200,"freshness":"HISTORICAL","locationSnapshot":null,"profileId":null,"timeSource":"UNSYNCED","utc":null}]}
```

Este ejemplo es simulado. El contrato de eventos y estados es `schemaVersion: 1`. Tipos conocidos: `ANOMALIA`, `NORMAL`, `ERROR_SENSOR`, `SIN_ENLACE`, `REINICIO`, `CALIBRANDO`, `PERFIL_NO_VALIDO`, `RECEPTOR_DESCONECTADO`, `RECEPTOR_RECONECTADO`, `EMISOR_DESCONECTADO`, `EMISOR_RECONECTADO`, `ERROR_COMUNICACION`, `SENSOR_CAIDO`, `SENSOR_RECUPERADO` y `DESCONOCIDO`. Para interoperabilidad aditiva se permite el espacio reservado `FUTURO_[A-Z][A-Z0-9_]{0,31}`; cualquier otro valor desconocido o arbitrario se rechaza. Los estados de detección conocidos son `NORMAL`, `ALERTA`, `REFERENCIA`, `ERROR_SENSOR`, `SIN_ENLACE`; `DESCONOCIDO` y `FUTURO_*` nunca se interpretan como `NORMAL` ni pueden activar la alarma automática. Lotes de 1–20; gateway/nodo aprovisionados; origen ligado al dispositivo. SIMULATED requiere DEMO_ENABLED=true y nunca se mezcla con consultas REAL. Contrato inicial acepta tiempo monotónico UNSYNCED, no UTC de medición no verificada. La fecha de ingesta es SERVER_UTC separada.

Transacción completa o rollback; identidad `(gateway,node,boot,eventId)` única; mismo contenido canónico es idempotente, distinto contenido devuelve 409. ACK `MYSQL_COMMIT` únicamente después de COMMIT. No representa ACK ESP-NOW, orden aplicada ni actuación del buzzer.

La lista temporal web conserva avisos visuales de la sesión y los deduplica por `(origin,gateway,node,boot,eventId)`; cada fila indica si tiene `storageId`/hora server (persistido) o solo observación local. Descartar el banner es solo visual y no modifica el evento original. No hay estado de lectura por usuario ni endpoint web de entrega push: push es un canal distinto, de mejor esfuerzo, y esta bandeja no infiere recepción/lectura. `/api/v1/events` conserva filtros, cursores y exportación; cobertura no garantizada.

La cuenta web dura 10 s medidos desde un deadline monotónico. Esperar, cancelar, cerrar, navegar, salir de sesión o perder conexión invalida el callback. Un timeout de navegador no es comando de hardware: la API anterior exige una anomalía REAL reciente y verificable; una acción iniciada manualmente exige contraseña actual y se audita. La señalización física autónoma del ESP32 no depende de este contador.

`POST /internal/v1/ingest/summaries`: schemaVersion/items, cada registro incluye nodeId,nodeBootId,sequence,origin,drill,receivedAtGatewayUptimeMs,valid,accelerationG `{x,y,z}` en g, detectionState, link, sensorOK, referenceReady, changeG, gyroscopeDps, rssiDbm, eventNumber, confirmedEventNumber, noAck y locationSnapshot. Los campos de diagnóstico V3 son opcionales para mantener compatibilidad con clientes anteriores. El adaptador V3 fija receivedAtGatewayUptimeMs=0 porque el JSON del receptor no expone su uptime; emitterUptimeMs conserva tiempo monotónico del emisor, ageAtObservationMs se deja en cero para preservar idempotencia y ninguno se presenta como UTC. Lectura inválida usa null. Identidad `(node,boot,sequence)`; el recolector consulta nominalmente cada 250 ms y solo ingiere secuencias nuevas. Retención inicial 7 días; eventos/auditoría 90 días. La ingestión de resúmenes de alta frecuencia no crea una entrada de auditoría por cada muestra; los eventos y las acciones administrativas sí se auditan.

`POST /internal/v1/ingest/serial-status`: `{status,port,source,detail}` con `status` limitado a `SIN DISPOSITIVO`, `CONECTADO`, `RECIBIENDO TELEMETRÍA`, `SIN DATOS`, `ERROR DE COMUNICACIÓN` y `source` a `SERIAL` o `HTTP`. UPSERT de una fila por gateway en `gateway_status`; alimenta `serialConnection` de `/api/v1/state`. El texto se sanitiza y se trunca; no modifica telemetría ni eventos.

`POST /internal/v1/authorize`: `{session,operation,sectorId}`. Solo state/diagnostics, con sesión vigente, alcance y rol comprobados en DB; diagnostics requiere administrador. Respuesta no cacheable. No admite comandos ni confía en identidad humana declarada.

Errores principales: 400 entrada/contrato, 401 sesión, 403 permisos/CSRF/origen, 404 ruta, 409 identidad/versión/último admin, 413 cuerpo, 429 login/registro push, 501 capacidad no implementada, 503 DB/push no disponible. No se exponen trazas ni secretos.

## Notificaciones push

Las transiciones autoritativas `NORMAL`/`ALERTA` de la ingesta y de la alerta manual se registran en `push_outbox` dentro de la misma transacción. `backend/bin/push-worker.php` reclama `push_deliveries`, envía FCM HTTP v1 con reintentos y elimina tokens `UNREGISTERED`. Un replay o una ingesta duplicada no crea otro push por `transition_key` único. El detalle de configuración, payload, worker, WSS y límites está en [push-websocket.md](push-websocket.md).
