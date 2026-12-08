# Notificaciones push y WebSocket en primer plano

Este documento describe la implementación de notificaciones FCM para la app
Android, el outbox del backend y el servicio WebSocket de actualización en
primer plano. La app sigue usando `GET /api/public/status` como fuente
autoritativa y como respaldo permanente.

> SismoAlert es un monitor experimental. Ni FCM ni el WebSocket garantizan la
> entrega de una alerta ni sustituyen las alarmas oficiales, la señalización
> física del receptor ni un plan de evacuación. FCM es un servicio "best
> effort": puede retrasar, agrupar o descartar mensajes por conectividad, modo
> Doze, ahorro de batería, permisos, force-stop o políticas del fabricante.

## 1. Alcance y arquitectura

```text
Ingesta autoritativa (resumen/evento) o alerta manual
        |
        | misma transacción MySQL
        v
publicStatus() -> cambio NORMAL/ALERTA
        |
        +--> push_state (estado autoritativo anterior)
        +--> push_outbox (una transición idempotente)
        +--> push_deliveries (una fila por token activo)
                         |
                         v
              backend/bin/push-worker.php
                         |
                         v
                 FCM HTTP v1 (HTTPS)
                         |
                         v
        Android: notificación de sistema (app en segundo plano/terminada)
        Android: mensaje foreground -> UI/alarma local (sin duplicar notificación)

App en primer plano:
  GET /api/public/status cada 5 s  (autoritativo, siempre activo)
  WSS /ws (servicio Node separado) (aceleración; solo estado público)

Al abrir o volver al primer plano:
  GET /api/public/status (reconciliación; nunca se aplica una alerta vieja)
```

Decisiones clave:

- El backend sigue calculando el estado con `publicStatus()`.
- Solo una transición real `NORMAL -> ALERTA` o `ALERTA -> NORMAL` genera un
  mensaje. `REFERENCIA`, `ERROR_SENSOR` y `SIN_ENLACE` no generan push.
- El push es una pista de transición. La app actualiza la UI de inmediato y
  después consulta la API; al abrir una notificación **no** aplica el payload
  como estado nuevo.
- El WebSocket es solo para primer plano y solo retransmite `{estado,
  receivedAt}`. No se usa en segundo plano ni sustituye el sondeo.
- No hay credenciales de Firebase, tokens FCM ni claves privadas en el
  repositorio ni en la app.

## 2. Backend: migración, endpoints y outbox

### 2.1 Migración

`backend/migrations/004.sql` crea:

| Tabla | Uso |
| --- | --- |
| `device_tokens` | Instalación anónima, hash SHA-256 y cifrado AES-256-GCM del token, plataforma, versión, último contacto |
| `push_state` | Fila única con el último estado autoritativo notificado (`NORMAL`/`ALERTA`) |
| `push_outbox` | Transiciones pendientes; `transition_key` es único e idempotente |
| `push_deliveries` | Entrega por token, intentos, backoff, estado y último código HTTP |
| `push_rate_limits` | Límites anónimos por IP e instalación |

La fila inicial de `push_state` es `NORMAL`. Así, la primera observación tras
desplegar no dispara un push por sí sola y la primera `ALERTA` real sí es una
transición. Las entregas referencian `device_tokens.id`, no el hash mutable.

`xampp/install.sql` incluye el mismo esquema para instalaciones XAMPP.
`tools/setup.sh` aplica la migración 004 una sola vez y añade
`PUSH_TOKEN_KEY` a `.local/runtime.env` si falta.

### 2.2 Endpoints públicos

`POST /api/public/push/token`

```json
{
  "installationId": "550e8400-e29b-41d4-a716-446655440000",
  "token": "fcm-token-de-la-instalacion",
  "platform": "android",
  "appVersion": "1.0.0"
}
```

- `installationId` debe ser UUID v4.
- El token se valida por longitud/caracteres, se guarda cifrado y solo se
  conserva su SHA-256 para identidad.
- Es idempotente: la misma instalación/token actualiza la fila.
- Un token pertenece a una sola instalación; si aparece en otra, se mueve.
- Límites: 30 registros por IP cada 10 minutos y 10 por instalación cada hora.
  `PUSH_MAX_DEVICES` acota el total activo (20 000 por defecto).
- Responde `{"registered":true}`.

`POST /api/public/push/token/revoke`

```json
{
  "installationId": "550e8400-e29b-41d4-a716-446655440000",
  "token": "fcm-token-de-la-instalacion"
}
```

- Requiere ambos valores; borra el token y, por cascada, sus entregas
  pendientes.
- Es idempotente y responde `{"revoked":true}`.

`POST /api/public/push/test` acepta solo `{ "installationId": "UUID-v4" }`.
La instalación debe tener un token activo. Encola un mensaje con
`source=DEVICE_TEST`, estado informativo `NORMAL` y `test=1`/`testId` en el
payload; no modifica `push_state` ni el estado público. Solo crea una entrega
para ese token, limita cada instalación a una solicitud por minuto y cada IP a
diez por diez minutos, y devuelve HTTP 202 con `testId`. El mensaje usa el canal
informativo (sin vibración de alerta) y no activa la alarma real de la app. La
recepción en la app confirma que el mensaje llegó; no garantiza que el sistema
operativo haya mostrado un banner ni que otras instalaciones reciban alertas.

Estos endpoints son anónimos y requieren `Content-Type: application/json` y un
`Origin` incluido en `APP_ORIGIN` o en `APP_ORIGIN_ALT` (lista separada por
comas), como el resto de mutaciones. El chequeo de `Host` sigue atado a
`APP_ORIGIN`. No aceptan datos de usuario, sector, ubicación ni diagnóstico.

### 2.3 Transiciones e idempotencia

`recordPublicStatusTransition()` se ejecuta dentro de la transacción de:

- `POST /internal/v1/ingest/summaries` (transición autoritativa de telemetría),
- `POST /internal/v1/ingest/events` (cuando el evento cambia el estado público),
- `POST /api/v1/manual-alert` (ACTIVAR/FINALIZAR).

El flujo es:

1. Leer `publicStatus()` (sigue siendo la única definición autoritativa).
2. Ignorar estados que no sean `NORMAL`/`ALERTA`.
3. Comparar con `push_state` usando `SELECT ... FOR UPDATE`.
4. Actualizar `push_state` de forma condicional.
5. Insertar en `push_outbox` con `transition_key = SHA-256(fuente|estado)`.
6. Crear una entrega por cada token activo.

Un reintento o una ingesta duplicada no crea otra transición. Un fallo del
push se registra y no revierte la ingesta autoritativa. Si no hay tokens
activos, el outbox queda sin entregas y se cierra en la siguiente pasada.

### 2.4 Worker

`backend/bin/push-worker.php` es un proceso CLI separado (servicio
`push-worker` en Compose):

- Reclama entregas `PENDING`/`RETRY` con bloqueo de 120 s.
- Obtiene un token OAuth2 de Google con la cuenta de servicio y envía FCM HTTP
  v1.
- Reintenta errores transitorios (red, 408, 429, 5xx) con backoff exponencial
  de 15 s a 32 min, máximo 8 intentos.
- Marca `DEAD` los errores permanentes del payload.
- Elimina el token si FCM responde `UNREGISTERED` o `SENDER_ID_MISMATCH`.
- Cierra el outbox cuando no quedan entregas pendientes.
- Registra solo códigos y contadores; nunca tokens completos, payloads ni
  credenciales.

Ejecución manual:

```sh
docker compose exec -T app php /app/backend/bin/push-worker.php --once
```

Sin credenciales FCM el worker avisa una vez y queda a la espera; la app sigue
funcionando con sondeo/WebSocket. El worker necesita salida HTTPS a
`fcm.googleapis.com` y `oauth2.googleapis.com`.

## 3. Configuración de Firebase y secretos

### 3.1 Proyecto Firebase

1. Crear un proyecto en Firebase Console.
2. Añadir una app Android con el `applicationId`
   `com.sismoalert.sismoalert_mobile` (o el que se use en la compilación).
3. Descargar `google-services.json` y colocarlo **solo** en
   `mobile/android/app/google-services.json`. Está excluido de Git.
4. En Cloud Messaging, habilitar Firebase Cloud Messaging API (HTTP v1).
5. Crear una cuenta de servicio con permiso para enviar FCM y descargar su
   clave JSON.

La app puede inicializarse de dos formas:

- **Con `google-services.json` presente:** el plugin de Gradle
  `com.google.gms.google-services` se aplica automáticamente y
  `Firebase.initializeApp()` usa la configuración de Android.
- **Sin ese archivo:** compilar con las opciones públicas de Firebase:

```bash
flutter build apk --release \
  --dart-define=API_BASE_URL=https://192.168.1.50:8443 \
  --dart-define=FIREBASE_API_KEY=... \
  --dart-define=FIREBASE_APP_ID=... \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=... \
  --dart-define=FIREBASE_PROJECT_ID=... \
  --dart-define=FIREBASE_STORAGE_BUCKET=...
```

Estas opciones son identificadores públicos de la app, no la clave privada de
la cuenta de servicio. La clave privada **nunca** va en Flutter ni en Git.

### 3.2 Credenciales del servidor

Colocar en `.local/push.env` (excluido de Git) o en el gestor de secretos del
despliegue:

```dotenv
FIREBASE_PROJECT_ID=mi-proyecto
FIREBASE_CLIENT_EMAIL=firebase-adminsdk-xxxxx@mi-proyecto.iam.gserviceaccount.com
FIREBASE_PRIVATE_KEY_ID=...
FIREBASE_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n"
FCM_BASE_URL=https://fcm.googleapis.com
PUSH_TOKEN_KEY=<64 caracteres hexadecimales>
PUSH_MAX_DEVICES=20000
PUSH_WORKER_INTERVAL=5
```

- `PUSH_TOKEN_KEY` debe tener 32 bytes (64 hex o base64 de 32 bytes). Cifra los
  tokens en reposo con AES-256-GCM. Si se pierde, los tokens guardados dejan de
  poder descifrarse y deben volver a registrarse.
- En producción, generar la clave con un CSPRNG y mantenerla fuera del
  repositorio y de las copias no cifradas.
- `FIREBASE_PRIVATE_KEY` admite `\n` escapados cuando se guarda en un archivo
  `.env` o en `backend/config/xampp.local.php`.
- No reutilizar la clave de prueba de `deploy/test.yaml`.
- `APP_ORIGIN_ALT` (backend PHP) acepta orígenes exactos adicionales para
  mutaciones, separados por comas; sirve para el dominio de ngrok sin cambiar
  `APP_ORIGIN`. No modifica el `Host` exigido ni sustituye TLS.

Para XAMPP, las mismas claves pueden ir en `backend/config/xampp.local.php`
(no versionado). Para Docker, `compose.yaml` carga `.local/push.env` de forma
opcional.

Si el backend queda en `http://localhost` y la app móvil entra por ngrok, no
cambies `APP_ORIGIN`: arranca el túnel con `ngrok http 80 --host-header=localhost`
y declara el dominio exacto en `APP_ORIGIN_ALT`. Así el colector local sigue
ingiriendo por loopback y el móvil puede registrar su token por HTTPS. Cambiar
`APP_ORIGIN` al dominio del túnel rompe el enlace local del ESP32.

## 4. App Flutter: comportamiento

### 4.1 Permiso y registro

- Android 13+ solicita `POST_NOTIFICATIONS`. Si se deniega, la app sigue
  funcionando con sondeo/WebSocket y la pantalla Info muestra el estado.
- Tras el permiso, se obtiene el token FCM, se registra por HTTPS y se guarda
  el UUID de instalación en SharedPreferences. El token no se guarda en claro
  en el dispositivo.
- `onTokenRefresh` vuelve a registrar automáticamente.
- Desactivar los avisos en Info revoca el token en el servidor y elimina el
  token local. Cambiar de servidor revoca el token del servidor anterior y lo
  registra en el nuevo.
- La app tolera que Firebase no esté configurado: muestra "No configuradas" y
  no bloquea el resto de funciones.

### 4.2 Mensajes

- **Primer plano:** `FirebaseMessaging.onMessage` actualiza la UI y la alarma
  local. No se muestra una notificación local duplicada.
- **Segundo plano/terminada:** Android muestra la notificación del bloque
  `notification`. El handler de background solo guarda una pista de
  transición; no dispara audio ni alarmas por sí solo.
- **Apertura:** `onMessageOpenedApp`/`getInitialMessage` solo reconcilian con
  `GET /api/public/status`. Nunca se aplica el payload como estado actual.
- **Duplicados:** se descartan por `transitionId` repetido, `sequence` no
  creciente o `transitionAt` anterior a la última observación autoritativa.
- **Reintentos viejos:** el payload incluye `transitionAt` (momento de la
  transición) y `sentAt` (momento del envío). La app usa `transitionAt` para
  decidir si el mensaje es viejo.
- **Refuerzo crítico:** cuando una alerta real (`ALERTA`/`ALERTA_MANUAL`) llega
  por FCM, la app programa una segunda notificación local 45 s después con un
  ID distinto (`1002`), el mismo canal de alarma, sonido y vibración. Nunca
  programa más de un refuerzo por ciclo: las entregas duplicadas del mismo
  `transitionId` y los sondeos de confirmación no lo repiten. Si antes del
  refuerzo llega `NORMAL` por FCM, sondeo o WebSocket, se cancela. Si el
  dispositivo no concede `SCHEDULE_EXACT_ALARM`, se usa una alarma inexacta
  como respaldo.

Payload de datos (además del bloque `notification`):

```json
{
  "estado": "ALERTA",
  "transitionId": "sha256-de-la-transicion",
  "sequence": "123",
  "transitionAt": "2026-12-04T10:00:00Z",
  "sentAt": "2026-12-04T10:00:02Z",
  "manual": "0"
}
```

Canales Android:

- `sismoalert_alarm_v1`: importancia máxima, sonido de alarma, vibración,
  prioridad máxima. Usado por alertas y por el refuerzo programado.
- `sismoalert_info_v1`: importancia normal, sin sonido. Usado por el regreso a
  normal y como canal por defecto de FCM.

### 4.3 Sondeo y WebSocket

- El sondeo cada 5 s (timeout 4 s) permanece siempre activo. Es la
  reconciliación autoritativa y el respaldo si FCM/WSS fallan.
- El WebSocket solo se conecta con la app en primer plano (`resumed`). Al pasar
  a segundo plano se cierra.
- Reconexión con backoff de 1 s a 30 s; heartbeat del servidor cada 30 s.
- Si el WebSocket entrega un estado, la UI se actualiza de inmediato y el
  siguiente sondeo confirma. Un mensaje `status-unavailable` o un cierre no
  cambia el estado mostrado.
- Nunca se considera una alerta guardada como nueva: al arrancar/reanudar se
  consulta la API y se conserva la última alerta solo como historial.

## 5. Servicio WebSocket

`ws/server.js` es un servicio Node separado. No mantiene peticiones
PHP/Apache abiertas y no lee tablas privadas: consulta
`GET /api/public/status` por HTTPS y retransmite solo estado público.

Variables:

| Variable | Uso |
| --- | --- |
| `WS_PORT` | Puerto interno (8444) |
| `WS_HOST` | Interfaz de escucha (0.0.0.0) |
| `WS_PATH` | Ruta (`/ws`) |
| `WS_TLS` | `true` para WSS |
| `WS_TLS_CERT` / `WS_TLS_KEY` | Certificado y clave del servicio |
| `APP_ORIGIN` | Origen permitido para navegadores |
| `WS_ALLOWED_ORIGINS` | Lista adicional separada por comas |
| `STATUS_URL` | URL interna de la API (`https://app:8443/api/public/status`) |
| `STATUS_HOST` | Valor exacto del encabezado `Host` que exige `APP_ORIGIN` |
| `STATUS_CA` | CA para verificar la API interna |
| `STATUS_SERVER_NAME` | Nombre del certificado de la API interna |
| `STATUS_INTERVAL_MS` | Sondeo interno (5000) |
| `STATUS_STALE_MS` | Antigüedad máxima antes de `status-unavailable` |
| `HEARTBEAT_MS` | Ping/pong (30000) |
| `WS_MAX_CONNECTIONS` / `WS_MAX_PER_IP` | Límites de conexión |

Notas de despliegue:

- `STATUS_HOST` es obligatorio cuando el nombre interno del contenedor
  (`app:8443`) no coincide con el `Host` público de `APP_ORIGIN`. Por defecto,
  `compose.yaml` usa `localhost:8443`.
- Los clientes nativos Android no envían `Origin`; se aceptan. Un navegador
  siempre envía `Origin` y debe coincidir exactamente con la lista permitida.
- El certificado WSS debe ser válido para el nombre/IP que usa el móvil. El
  certificado de desarrollo `.local/tls/server.crt` solo cubre
  `localhost`/`127.0.0.1`; para LAN se necesita un certificado con el SAN
  correcto y la CA instalada en el dispositivo.
- Publicar el WSS por un proxy inverso con TLS, sin abrir el puerto interno a
  Internet. No desactivar la verificación TLS.
- Health check: `GET /healthz` devuelve clientes, último estado y antigüedad.
- El servicio no reenvía mensajes de clientes; cualquier mensaje recibido
  cierra la conexión.

URL en la app:

- Por defecto se deduce de `API_BASE_URL`, cambiando `https` por `wss` y usando
  `WS_PORT` (8444) y `WS_PATH` (`/ws`). Si el host es de ngrok se desactiva la
  deducción porque el túnel de XAMPP solo publica la API HTTP; en ese caso el
  sondeo cada 5 s sigue activo. Se puede fijar explícitamente:

```bash
--dart-define=WS_URL=wss://sismoalert.midominio.com/ws
--dart-define=WS_ENABLED=true
```

- `WS_ENABLED=false` desactiva solo el WebSocket; el sondeo sigue.

## 6. Android

- `AndroidManifest.xml` declara `INTERNET`, `VIBRATE`, `WAKE_LOCK`,
  `POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT` y `SCHEDULE_EXACT_ALARM`,
  además de los metadatos de canal/icono/color por defecto de FCM.
- La notificación inicial de una alerta usa el ID local `1001` (o la
  notificación de FCM cuando la app está en segundo plano/terminada). El
  refuerzo usa el ID `1002`, por lo que Android vuelve a mostrar cabecera,
  reproducir sonido y vibrar. El usuario puede desactivar el canal de alarma;
  en ese caso el sistema no fuerza sonido.
- `google-services.json` no se versiona. El plugin de Gradle solo se aplica si
  el archivo existe.
- El icono `@drawable/ic_stat_sismo` y el color `@color/brand_navy` se usan en
  las notificaciones del sistema.
- El sonido de alarma local (`res/raw/alarm.wav`) y el canal de máxima
  importancia son independientes de FCM. Si Android bloquea el canal, la
  notificación no sonará aunque el push llegue.
- En Android 14+ el usuario puede restringir notificaciones de pantalla
  completa; la app no puede saltarse esa decisión.

## 7. Pruebas y verificación

Backend (requiere PHP y MySQL locales o el stack de pruebas):

```sh
php backend/tests/push_logic_test.php
docker compose exec -T app php /app/backend/tests/push_worker_test.php
```

Integración (stack aislado `sismoalert-test`):

```sh
npm run test:integration
```

Cubre registro/revocación anónima, validación de token, transición a alerta,
transición a normal, alerta manual, replay sin duplicados, worker con reintento,
idempotencia y limpieza de token inválido.

WebSocket (sin red):

```sh
npm test
```

Incluye pruebas de lista de orígenes, estado público mínimo y límites de
conexión. No se ejecutó aquí una prueba de entrega FCM real: requiere un
proyecto Firebase y credenciales externas.

Flutter (requiere SDK instalado):

```sh
cd mobile
flutter pub get
flutter analyze
flutter test
```

Las pruebas cubren parseo de push, supresión de duplicados, permiso denegado,
registro/renovación de token, mensajes foreground/background/apertura,
reconexión WebSocket y respaldo por sondeo.

## 8. Limitaciones y modelo de amenaza

- **FCM no es garantía de entrega.** Puede retrasar o descartar mensajes. No
  usar la app como única señal de evacuación.
- **El WebSocket no es una garantía.** Solo funciona con la app en primer
  plano, red disponible y certificado válido.
- **El sondeo es el respaldo.** Si FCM y WSS fallan, la app detecta el cambio
  en el siguiente sondeo, con la latencia correspondiente.
- **Registro anónimo.** Cualquiera que alcance el endpoint puede registrar un
  token válido y recibir alertas; no hay autenticación de usuario ni
  attestation de dispositivo. Los límites por IP/instalación y el tope global
  reducen abuso, pero no lo eliminan. Una atestación (Play Integrity) o un
  registro autenticado reducirían el abuso a costa de privacidad, complejidad y
  dependencia de servicios de Google; no se implementaron en esta fase.
- **Tokens en reposo.** Se cifran con AES-256-GCM y se indexan por SHA-256. Si
  se compromete `PUSH_TOKEN_KEY`, hay que rotarla y forzar el re-registro.
- **Metadatos mínimos.** El backend no guarda usuario, sector, ubicación ni
  diagnóstico junto al token. El payload público solo lleva estado y
  transición.
- **Fuerza de parada.** Si el usuario fuerza la detención de la app, Android
  puede no entregar pushes hasta que vuelva a abrirla. No hay forma legítima de
  evitarlo.
- **Batería/Doze.** Los fabricantes pueden agrupar o retrasar notificaciones.
  El canal de alarma y la prioridad alta ayudan, pero no garantizan entrega
  inmediata.
- **Certificados.** Un certificado inválido o una CA no instalada impiden WSS
  y la API. No se debe desactivar TLS en producción.
- **Canales silenciados.** Si el usuario bloquea el canal de alarma, la app no
  puede forzar sonido. La pantalla completa y el sonido local dependen de
  permisos y ajustes del sistema.

## 9. Solución de problemas

| Síntoma | Revisar |
| --- | --- |
| "No configuradas" en Info | `google-services.json` o defines `FIREBASE_*`; proyecto Firebase |
| "Permiso denegado" | Ajustes de Android → Notificaciones → SismoAlert |
| El token no se registra | `PUSH_TOKEN_KEY`, migración 004, HTTPS/Origin, logs del backend; por ngrok, `APP_ORIGIN_ALT` y `--host-header=localhost` |
| El worker no envía | `FIREBASE_*` completos, clave privada válida, salida HTTPS, logs del worker |
| FCM responde 404/UNREGISTERED | Token obsoleto; el worker lo elimina y la app lo renueva al abrir |
| No llega push con app cerrada | Ahorro de batería, force-stop, notificaciones bloqueadas, FCM |
| WSS no conecta | `WS_URL`, certificado/SAN, CA instalada, `STATUS_HOST`, firewall |
| WSS conecta pero no actualiza | `STATUS_URL`, `STATUS_CA`, `STATUS_SERVER_NAME`, `APP_ORIGIN`, logs del servicio |
| Navegador recibe 403 en WSS | `Origin` no está en `WS_ALLOWED_ORIGINS`/`APP_ORIGIN` |
| Push viejo reactiva alarma | Verificar `transitionAt`; la app descarta transiciones anteriores a la última observación |
