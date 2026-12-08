# SismoAlert Offline

Panel local de vibraciones en español, con telemetría local y un mapa offline de calles y edificios para la ubicación del nodo. HTML/CSS/JavaScript modular y Canvas; API PHP 8.4.14/PDO; MySQL 8.4.7/InnoDB. Dos roles: **USUARIO** y **ADMINISTRADOR**, con autorización efectiva por sector. Incluye además una **app Android (Flutter)** en `mobile/` que consulta `GET /api/public/status`, recibe notificaciones FCM en segundo plano/terminada y usa un WebSocket solo en primer plano como aceleración.

> Monitor experimental de vibraciones. No predice terremotos ni sustituye las alertas oficiales.

## Estado de la entrega

Implementados: frontend adaptable, estados independientes y caducidad, demostración explícita, sesiones HTTPS, cuentas/sectores/revocación, actividad de cuentas y cierre administrativo de sesiones, protección concurrente del último administrador, seguimiento auditable de incidentes, configuración versionada, auditoría filtrable, historial paginado y exportable, bandeja que distingue eventos persistidos de avisos de sesión, ubicación administrativa versionada por nodo, gráficas y telemetría incremental, ingesta transaccional/idempotente y un historial local de alertas en la app móvil. El historial y la entrega push no implican cobertura completa ni lectura por una persona.

**Nuevo cliente móvil:** `mobile/` contiene una app Android Flutter para los ocupantes del edificio (estado, alarma visual/sonora/vibratoria, evacuación, historial de notificaciones e información). No tiene login ni se conecta al ESP32: consulta la API pública del Dashboard, recibe notificaciones FCM con la app en segundo plano/terminada y un WebSocket solo en primer plano. El sondeo sigue siendo la fuente autoritativa y el respaldo. No se requieren cambios en firmware ni en el panel web.

**Integración de hardware V3:** el repositorio ahora incluye el firmware completo de la pareja **SismoAlert Integral V3** dentro de `firmware/` (`SismoAlert_Integral_V3_Emisor` y `SismoAlert_Integral_V3_Receptor`), junto con su protocolo binario compartido (`protocolo_v3.h`) y recursos embebidos. El emisor y el receptor ya fueron validados físicamente por el usuario sobre ESP32 con comunicación ESP-NOW cifrada, y **ambos ESP32 fueron actualizados a la última versión del firmware** de este repositorio. En paralelo, el recolector PHP en el PC (`tools/esp32-collector.php`) usa la **salida serial USB NDJSON del receptor como enlace principal** (lector `tools/serial-reader.ps1` con auto-detección de puerto) y consulta `http://192.168.4.1/api/estado` solo como **respaldo automático**; registra secuencias, eventos reales y el estado de conexión en MySQL/MariaDB y alimenta el dashboard autenticado. El panel web embebido del receptor y su señalización física permanecen autónomos e independientes. Para la ejecución integrada con el dashboard local se requiere aprovisionar el token en el equipo (`tools/provision-esp32.ps1`), configurar XAMPP o Docker y mantener el recolector activo. Véase [guía XAMPP + ESP32](xampp/README.md), [notas de integración](docs/integration-notes.md), [contrato NDJSON](docs/serial-ndjson.md) y [guía de pruebas del enlace serial](docs/test-serial.md).

### Avances de esta iteración: enlace serial USB como fuente principal

Todo lo siguiente está implementado y verificado en equipo real (ESP32 + XAMPP/Apache + MariaDB):

- **Receptor NDJSON:** `emitirSerialNDJSON()` emite **una línea JSON por actualización válida** (paquete `DATO`, `EVENTO` y la transición a `SIN_ENLACE`), con el campo `antiguedadMs` y búfer ampliado a 720 B. Es el único cambio de firmware: `protocolo_v3.h`, el emisor, los LED y el buzzer **no se modifican**.
- **Cinco estados de conexión** reportados al backend: `SIN DISPOSITIVO`, `CONECTADO`, `RECIBIENDO TELEMETRÍA`, `SIN DATOS` y `ERROR DE COMUNICACIÓN`, persistidos por `POST /internal/v1/ingest/serial-status` en la tabla `gateway_status` (migración `backend/migrations/003.sql`, junto a `manual_alerts`).
- **Colector resistente a fallos** (`tools/esp32-collector.php`): auto-detección y reconexión del puerto, **respaldo WiFi automático** a `http://192.168.4.1/api/estado` tras `SERIAL_FALLBACK_MS` (8 s) sin telemetría USB, timeouts acotados a 2 s, log sin búfer y **canal lector por archivo** (`.local/serial-stream.ndjson`) por limitaciones de `proc_open()` en Windows. Se envían **lotes de hasta 20 muestras cada 0,5 s** (colas en memoria) con cabecera `Host` pública aunque la ingesta vaya por `localhost`, reloj monotónico para el reporte de estado y sin líneas de depuración ruidosas.
- **Dashboard en tiempo real (web):** telemetría incremental `GET /api/v1/telemetry?after=<cursor>`, gráfica de intensidad en Δg respecto a una línea base móvil, escala adaptativa y animación continua; los ejes X/Y/Z se actualizan desde muestras reales recibidas.
- **Avisos y cuenta regresiva:** bandeja distingue eventos con `storageId`/hora de servidor de avisos observados solo durante la sesión. La entrega push es un canal separado y no se reporta como recibida/leída en la web. Ante una anomalía REAL reciente, el administrador tiene 10 s (deadline monotónico) para esperar/cancelar o escoger activación manual; el timeout solo continúa si API verifica que el evento y sensor/enlace siguen vigentes. Las acciones manuales de alerta general requieren reingresar contraseña y se auditan. Esto no controla la alarma física autónoma.
- **Ubicación administrativa del nodo:** formulario protegido por rol y sector, con versiones, validación y auditoría. La ubicación se guarda solo en el servidor (`appliedToHardware=false`) y nunca se publica en endpoints anónimos ni se confunde con GPS o cobertura.
- **Contrato v1 de estados/eventos:** los valores futuros solo usan `FUTURO_*` acotado; los estados desconocidos se muestran no disponibles/desconocidos, nunca como NORMAL. El firmware V3 y su prueba QoS no se modifican.
- **Rendimiento y esquema:** migración `005.sql` añade el índice de última telemetría; `006.sql` crea versiones de ubicación administrativa; `007.sql` añade seguimiento de incidentes y actividad de cuentas; `008.sql` siembra la referencia administrativa inicial del nodo REAL (`-17.3976181, -66.1495058`, radio 100 m) solo si ya existe un administrador y el nodo aún no tiene versión. `tools/setup.sh` aplica las migraciones 002–008 si faltan.
- **Dashboard ampliado para ADMINISTRADOR:** franja de conexión con los 5 estados, puerto y fuente; tarjeta de estado del receptor (`NORMAL`, `REFERENCIA`, `ALERTA`, `ERROR_SENSOR`, `SIN_ENLACE`); telemetría con RSSI, intensidad (`cambio`), fecha/hora y antigüedad.
- **Alerta general manual:** botones `ACTIVAR ALERTA GENERAL` / `FINALIZAR ALERTA` con el mismo comportamiento que una alerta real (solo ADMINISTRADOR, con CSRF, idempotentes, evento `MANUAL:<sector>:<hex>` y auditoría `MANUAL_ALERT`), guardados en `manual_alerts` sin enviar comandos ESP-NOW.
- **API pública preparada y consumida por la app móvil:** `GET /api/public/status` devuelve `NORMAL`, `ALERTA`, `REFERENCIA`, `ERROR_SENSOR` o `SIN_ENLACE`; no requiere sesión ni expone sectores, coordenadas ni nodos. La alerta manual se reporta como `ALERTA`. La app `mobile/` ya consume este endpoint.
- **Detección USB independiente del orden de conexión:** `tools/serial-reader.ps1` solo acepta adaptadores USB-serial identificados por PnP (CP210x, CH340/CH341, CH9102, FTDI, Prolific, Espressif); ya no cae en `COM1` ni en un puerto genérico. En `AUTO` reescanea cada ~3 s mientras el puerto está abierto, así que detecta el receptor aunque el colector se haya iniciado antes de enchufarlo, al desenchufar/reenchufar o al cambiar de puerto USB. Si el adaptador no se identifica por PnP, fija `SERIAL_PORT=COMx` o `.local/serial-port.json`.
- **Push FCM configurado en XAMPP:** cuenta de servicio (`FIREBASE_*`) y `PUSH_TOKEN_KEY` en `xampp.local.php`, `google-services.json` en `mobile/android/app/` y `backend/bin/push-worker.php` activo. La app registra su token en `device_tokens` y el worker entrega las transiciones del outbox con reintentos e idempotencia; verificado el intercambio OAuth con Google y el APK con la configuración Firebase embebida. Limitaciones: el *force-stop* de Android no entrega hasta reabrir y el ahorro de batería/Doze puede retrasar avisos.
- **App móvil por ngrok sin romper el enlace local:** `APP_ORIGIN_ALT` permite declarar orígenes HTTPS adicionales para mutaciones (el dominio del túnel) manteniendo `APP_ORIGIN=http://localhost` y el `Host` local. El túnel debe arrancar con `ngrok http 80 --host-header=localhost`; así dashboard y colector siguen en local y la app puede registrar su token y consultar el estado por HTTPS. Véase [guía XAMPP](xampp/README.md).
- **Corrección en la app móvil:** la etiqueta `ALERTA RECIBIDA` / `ÚLTIMA ALERTA CONOCIDA · SIN CONEXIÓN` de `alarm_overlay.dart` ahora usa `widget.online`; antes esa vista no compilaba.
- **Verificación ejecutada:** `npm test` → **28/28** y `flutter test` → **31/31** (última ejecución); `php -l` limpio en archivos PHP editados; verificación en vivo del dashboard con Playwright (gráfica en movimiento, insignia `RECIBIENDO TELEMETRÍA`, historial con tipos de comunicación) y prueba real de desenchufar/reenchufar el USB. La guía completa de 11 criterios de aceptación está en [`docs/test-serial.md`](docs/test-serial.md).

### Avances de esta iteración: notificaciones móviles e indicador visual

- **Zona de peligro en el mapa del Dashboard:** en `ALERTA` y `ALERTA_MANUAL` el círculo de cobertura se muestra en rojo semitransparente con borde intenso y un pulso suave; conserva exactamente el mismo centro, la misma ubicación y el mismo radio. En `NORMAL`, `REFERENCIA`, `SIN_ENLACE` y `ERROR_SENSOR` se mantiene la apariencia original. La animación respeta `prefers-reduced-motion`.
- **Mapa visible del nodo:** la tarjeta «Ubicación del nodo» dibuja en el canvas el mismo extracto cartográfico de OpenStreetMap que el firmware del receptor (calles, edificios, parques y agua), precargado en `web/assets/map/local-map.json`. No necesita internet ni envía coordenadas a terceros; el enlace «Abrir en Google Maps» solo se usa si el operador lo pulsa. El círculo de referencia se dibuja a escala real y en `ALERTA`/`ALERTA_MANUAL` pasa a rojo pulsante; las coordenadas siguen siendo configuradas, no GPS, y no representan cobertura ni alcance.
- **Pestaña `Notificaciones` en la app móvil:** historial local de alertas recibidas (tipo, fecha y hora), del más reciente al más antiguo, limitado a **100 eventos** y guardado en el dispositivo con SharedPreferences. Se registra una entrada al entrar o cambiar de tipo de alerta, no en cada sondeo, y no se envía nada a ningún servidor.
- **Pantalla `Info` simplificada:** se retiraron el cambio manual de servidor y la prueba FCM dirigida desde la interfaz; permanecen la versión, el estado de conexión, la última actualización, la última alerta, el interruptor de notificaciones push, el ajuste `Texto grande` y la prueba local de sonido/vibración.
- **Pestaña `Evacuar` reordenada:** primero el plano de evacuación, luego las instrucciones y al final el plan personal sin conexión y la práctica de simulacro, con una secuencia más clara.
- **Referencia administrativa del nodo:** la ubicación versionada del nodo REAL queda en `-17.3976181, -66.1495058` (radio 100 m), sembrada por `008.sql` y también reflejada en la demostración web; no se modifican firmware, NVS, protocolo, USB ni APK.

### Correcciones aplicadas en esta revisión obligatoria

1. **Login como pantalla inicial:** sin sesión válida el body del panel lleva clase `unauthenticated` y el dashboard solo renderiza la vista de login (barra lateral, panel, gráficas, mapas y alertas ocultos); el poller deja de pedirlos. Sesión, cierre y rutas privadas protegidas.
2. **Aviso informativo:** el bloque «Monitor experimental de vibraciones. No predice terremotos ni sustituye las alertas oficiales» fue eliminado del dashboard (frontend y backend por su origen; no existía en backend operativo). La app móvil nueva lo conserva únicamente en su pantalla «Info».
3. **Alerta general manual:** corregido el `TypeError` en `query(...,[$node['id']])` (parámetro entero en vez de array) que devolvía `500 No se pudo completar la operación`; ahora ACTIVAR/FINALIZAR responden bien y la API pública refleja la alerta.
4. **Ubicación del nodo:** la NDJSON del receptor y el snapshot del colector incluyen `radioReferenciaM`; el mapa dibuja el marcador con coordenadas y radio, y expone un error claro si faltan coordenadas.
5. **Gráficas:** se corrigió el hueco por saltos de secuencia con muestreo cada 500 ms (0,25 s de telemetría), lo que rompía la línea en tramos de un punto; ahora la línea es continua, se desplaza y muestra muestras reales.

## Arquitectura integral y Firmware V3

El sistema completo opera en tres capas desacopladas:

```text
MPU6050 (I2C) -> ESP32 Emisor V3 --[ESP-NOW CCMP, 104 B, ch 6]--> ESP32 Receptor V3 (LEDs/Buzzer + 192.168.4.1)
                                                                          |
                                                                          | serial USB NDJSON (principal) · GET /api/estado (respaldo)
                                                                          v
                                                              PC / tools/esp32-collector.php
                                                                          |
                                                                          | POST /internal/v1/ingest/* (Bearer token)
                                                                          v
                                                         Backend PHP + MySQL/MariaDB -> Dashboard web/ + app Android (mobile/)
```

### 1. Emisor (`firmware/SismoAlert_Integral_V3_Emisor`)
- **Plataforma y compilación:** ESP32 (`ESP32 Dev Module`, core Espressif `3.3.12`).
- **Sensor y bus I2C:** MPU6050 en dirección `0x68` (`SDA = GPIO 21`, `SCL = GPIO 22`, reloj `100 kHz`, timeout `50 ms`), leyendo aceleración (±2 g, `16384 LSB/g`) y giroscopio (±250 °/s, `131 LSB/°/s`).
- **Referencia y detección en borde (`Detector`):**
  - Calibración inicial con **40 muestras estables** (desviación estándar ≤ `0.02 g` en aceleración y ≤ `3.0 °/s` en giroscopio) para fijar la línea base de 6 ejes.
  - Cálculo de magnitud de cambio en aceleración (`cambio = sqrt(dx² + dy² + dz²)`): entra a `ALERTA` con `cambio >= 0.12 g` durante 2 muestras consecutivas y retorna a `NORMAL` con `cambio <= 0.06 g` durante 8 muestras consecutivas.
  - **Diagnóstico remoto del sensor:** si falla `WHO_AM_I` (`0x75 != 0x68`) o la lectura I2C, cambia a `ERROR_SENSOR`, incrementa `erroresI2C`, mantiene activo el enlace ESP-NOW e intenta recuperar el MPU6050 cada `5000 ms`.
- **Telemetría y eventos confiables:** envía paquetes `DATO` cada `250 ms` (`PERIODO_MS`). Los cambios de estado generan paquetes `EVENTO` en una cola de 8 entradas (hasta 4 intentos separados por `400 ms`, caducidad a `2000 ms`) que esperan `ACK` de aplicación del receptor.
- **Ubicación persistida:** guarda una sola vez en NVS (`Preferences` namespace `sa_geo_v2`) las coordenadas de demostración (`nodo = 1`, `lat = -17.39779`, `lon = -66.14954`, `radio = 100 m`). No representa GPS en tiempo real.

### 2. Protocolo V3 y enlace radio (`protocolo_v3.h` y `claves_enlace.h`)
- **Transporte:** ESP-NOW cifrado con CCMP (`PMK_ENLACE` y `LMK_ENLACE` de 16 bytes) en el **canal 6**, con direcciones MAC emparejadas. *Nota de seguridad: no publicar ni exponer las claves reales de `claves_enlace.h` en documentación pública.*
- **Estructura `Paquete` (104 bytes):** firma `0x5349534D`, `version = 3`, validación estricta de rangos en recepción (`validar()`).
- **Tipos de mensaje (`Tipo`):** `DATO (1)`, `EVENTO (2)`, `ACK (3)`, `INICIAR_QOS (4)`.
- **Estados (`EstadoSensor`):** `REFERENCIA (0)`, `NORMAL (1)`, `ALERTA (2)`, `ERROR_SENSOR (3)` (el receptor añade `INICIANDO` y `SIN_ENLACE` cuando vence `VIGENCIA_MS = 2500 ms`).
- **Banderas (`flags`):** `Q_ACTIVA (1)`, `Q_TERMINADA (2)`, `EVENTO_SIN_ACK (4)`.

### 3. Receptor (`firmware/SismoAlert_Integral_V3_Receptor`)
- **Red y servidor local:** ESP32 en modo `WIFI_AP_STA` (canal 6), SoftAP `SismoAlert_Offline` (clave `SismoAlert2026`), IP `192.168.4.1/24` y servidor HTTP en puerto `80`.
- **Señalización física autónoma:**
  - LED verde (`GPIO 25`): fijo en `NORMAL`, parpadeo cada `250 ms` en `REFERENCIA`.
  - LED rojo (`GPIO 26`): fijo en `ALERTA`, parpadeo cada `500 ms` en `SIN_ENLACE`, `ERROR_SENSOR` o `INICIANDO`.
  - Buzzer (`GPIO 33`): pulso de `150 ms` cada `1000 ms` en `ALERTA`.
- **Procesamiento y deduplicación:** cola de recepción de 48 tramas, conteo de descartes, control por identificador de arranque del emisor (`bootTx`) y `secuencia`, y cola de hasta 16 respuestas `ACK`.
- **Pruebas QoS desde el panel:** ejecuta ráfagas de **300 solicitudes** (`Q_TOTAL = 300`, ~75 s + 3 s de cierre, timeout de 120 s) midiendo paquetes únicos, duplicados, descartes, errores I2C, PDR (%) y RSSI (medio, mínimo, máximo), además de listar índices faltantes.
- **Persistencia en NVS (`sa_v3_log`):**
  - Anillo de **64 eventos** (`INICIO_RECEPTOR`, `CAMBIO_ESTADO`, `ARRANQUE_EMISOR`, `EVENTO_RECIBIDO`, `QOS_INICIO`, `QOS_FIN`, `QOS_INCOMPLETA`, `ERROR_LOCAL_ACK`), guardado cada 30 s cuando hay cambios.
  - Último resultado completo de prueba QoS (`ResultadoGuardado`), restaurado al reiniciar.
- **Endpoints HTTP embebidos en el receptor (`192.168.4.1`):**
  - `GET /`: Panel Integral V3 (`pagina_web.h`), con gráfica local de hasta 240 muestras.
  - `GET /api/estado`: telemetría actual en JSON (estado, ejes `ax..gz`, `cambio`, RSSI, contadores de eventos/ACK y últimos 8 `puntos`).
  - `GET /api/qos` y `POST /api/qos/iniciar`: consulta e inicio de la prueba QoS de 300 mensajes.
  - `GET /qos.csv` y `GET /historial.csv`: exportación directa en CSV.
  - `GET /api/historial`: historial JSON de los últimos 64 eventos.
  - `GET /mapa-local.json`: extracto cartográfico offline de OpenStreetMap (ODbL 1.0, centro `-17.39779, -66.14954`) servido en gzip desde `mapa_datos.h`.
- **Salida serial USB (NDJSON):** la UART USB del receptor emite **un objeto JSON por línea** a `115200` baudios con el estado completo (`estado`, `secuencia`, `rssi`, `cambio`, `antiguedadMs`, ejes, etc.) en cada actualización válida. Es el enlace principal del dashboard; contrato en [`docs/serial-ndjson.md`](docs/serial-ndjson.md). `protocolo_v3.h`, el emisor, los LED y el buzzer no se modifican.

Más detalles de instalación y pruebas físicas en [LEEME del Emisor](firmware/SismoAlert_Integral_V3_Emisor/LEEME.md), [LEEME del Receptor](firmware/SismoAlert_Integral_V3_Receptor/LEEME.md) y [atribución cartográfica](firmware/SismoAlert_Integral_V3_Receptor/FUENTE_Y_LICENCIA.txt).

## Aplicación móvil Android (Flutter)

`mobile/` es una app Flutter para los ocupantes del edificio. No tiene login, registro, recuperación de contraseña ni conexión directa al ESP32: consulta `GET /api/public/status` cada 5 s (timeout 4 s) y al volver a primer plano como fuente autoritativa y respaldo; además recibe notificaciones FCM en segundo plano/terminada y actualizaciones por WebSocket solo en primer plano. Requiere Flutter 3.22+ (Dart 3.4+), Android SDK 34 y JDK 17.

- **Estado:** tarjeta principal de alto contraste con etiqueta e icono grandes; `NORMAL` (azul marino), `ALERTA` (rojo), `ALERTA_MANUAL` (naranja), `SIN_ENLACE` (gris), `REFERENCIA` (azul) y `ERROR_SENSOR` (amarillo); valores desconocidos se muestran como `DESCONOCIDO`. La API añade fuente, hora de recepción y edad de la muestra; la app identifica muestras caducadas, distingue las alertas manuales por su fuente y no presenta el último estado offline como confirmación actual. `NORMAL` no certifica condiciones del edificio.
- **Interfaz:** rediseño minimalista y plano (sin degradados) sobre fondo blanco `#FFFFFF`, texto oscuro `#111827`, azul marino `#0F172A` como color primario y amarillo `#FACC15`/`#EAB308` como acento. Optimizada para orientación vertical: barra superior con indicador de conexión, tarjetas con borde sutil, navegación inferior de cuatro pestañas (`Estado`, `Evacuar`, `Notificaciones`, `Info`) y todos los textos visibles en español.
- **Alarma** (solo `ALERTA`/`ALERTA_MANUAL`): pantalla completa pulsante, sonido local en bucle (`assets/audio/alarm.wav`), vibración nativa intensa (`VibrationEffect`), wake lock y notificación de máxima importancia con intent de pantalla completa (`res/raw/alarm.wav`). «Silenciar en este dispositivo» detiene sonido/vibración/notificación sin cerrar la pantalla roja; un nuevo tipo de alerta la reactiva. «Cómo evacuar» abre el plano sin detener la alarma.
- **Evacuación:** plano real de la ULAT (`assets/images/plano_evacuacion_ulat.jpg`) con zoom e instrucciones en tarjetas; el recurso es reemplazable.
- **Plan offline y práctica:** la pestaña `Evacuar` permite guardar en el teléfono un número local de emergencias, contacto, descripción de ubicación y punto de encuentro; abrir marcador o borrador SMS requiere acción del usuario. No hay envío automático ni permiso GPS. El simulacro es local y no activa alarmas.
- **Notificaciones:** la pestaña `Notificaciones` muestra un historial local de alertas recibidas con tipo, fecha y hora, ordenado de la más reciente a la más antigua y limitado a 100 eventos. Se guarda solo en el dispositivo (SharedPreferences) y no se sincroniza con el servidor.
- **Info:** versión, estado de conexión, última actualización, última alerta, interruptor para activar/desactivar las notificaciones push, ajuste global `Texto grande` y prueba local de sonido/vibración/notificación por 5 s; ninguna prueba cambia el estado real. La URL del servidor se fija al compilar con `--dart-define=API_BASE_URL=...`; por defecto apunta a `https://stubble-earflap-upside.ngrok-free.dev/DashboardSismoAlert`.
- **Sin conexión:** muestra el último estado guardado con fecha (SharedPreferences) y no dispara la sirena por un estado antiguo.
- **Requisitos del servidor:** HTTPS obligatorio fuera de loopback (`403 HTTPS_REQUIRED`), `Host` exacto según `APP_ORIGIN` (`403 HOST_REJECTED`) y certificado de confianza para el dispositivo. Para laboratorio existe `--dart-define=ALLOW_BAD_CERTS=true`, ignorado en release.
- **Push y WebSocket:** FCM entrega notificaciones con la app en segundo plano/terminada; el WebSocket independiente (`ws/`) actualiza solo con la app en primer plano. El sondeo cada 5 s sigue siendo la reconciliación autoritativa. `backend/bin/push-worker.php` envía el outbox FCM con reintentos e idempotencia. Las alertas reales programan un refuerzo local único 45 s después (ID distinto, sonido y vibración) que se cancela si el estado vuelve a `NORMAL`.
- **Push en XAMPP:** con `google-services.json`, las claves `FIREBASE_*`, `PUSH_TOKEN_KEY` y el worker activo, la app registra su token y recibe notificaciones en segundo plano/terminada. El backend puede seguir en `http://localhost`; para el móvil por ngrok usa `ngrok http 80 --host-header=localhost` y declara el dominio en `APP_ORIGIN_ALT` (véase la [guía XAMPP](xampp/README.md)). La prueba push dirigida desde **Info** solo afecta a esa instalación.
- **Limitación:** FCM y WebSocket son de **mejor esfuerzo** y no garantizan entrega ni puntualidad: dependen de red, certificado, permisos, ahorro de batería/Doze, force-stop y políticas del fabricante. El sondeo solo funciona con la app ejecutándose. Para alertas críticas se requieren las alarmas oficiales, la señalización física del receptor y un plan de evacuación.

Compilación resumida (detalle, firma y solución de problemas en el [manual de la app móvil](mobile/MANUAL_COMPILACION.md)):

```bash
cd mobile
flutter pub get
flutter build apk --release --dart-define=API_BASE_URL=https://192.168.1.50:8443
```

El APK de release se firma con la clave de depuración para que sea instalable; para distribución formal se configura un keystore propio.

## Inicio local

Requisitos: Docker Engine + Compose ≥2.24.4, Bash, Python 3, OpenSSL, curl y Node ≥22 (probado con Node 24.22.1). No se requieren PHP/MySQL en el host. Imágenes fijadas por digest en Dockerfile/Compose; dependencias JS de pruebas fijadas en package-lock.json.

```sh
npm ci --cache .local/npm
./tools/setup.sh
./tools/admin.sh bootstrap mi-administrador
```

El último comando solicita una contraseña propia sin mostrarla y solo funciona cuando no existen cuentas. No hay cuenta universal ni registro público. La instalación genera credenciales aleatorias en `.local/runtime.env` y una CA/certificado de **desarrollo** en `.local/tls`. Estos archivos están excluidos de Git. No publicar, copiar a documentación ni compartir claves privadas.

El servidor escucha HTTPS en loopback, puerto 8443; la CA de desarrollo es `.local/tls/ca.crt`. Instale únicamente ese certificado público en el almacén de confianza del navegador de pruebas. No desactive TLS. La interfaz HTTP del puerto 8080 no acepta API ni credenciales. MySQL no publica puertos al host; su red Docker es interna y solo compartida con la API. La cuenta de ejecución tiene SELECT/INSERT/UPDATE/DELETE, no DDL. La instalación/migración usa una cuenta de operador distinta.

`tools/setup.sh` puede repetirse: conserva secretos, certificados, cuentas e historial; aplica la migración inicial 001 y aplica 002–008 una sola vez según `schema_migrations`. Añade `PUSH_TOKEN_KEY` a `.local/runtime.env` si falta. No borre volúmenes para actualizar. Renueve certificados antes de expirar (90 días para el de desarrollo). Las credenciales FCM van en `.local/push.env` o en el gestor de secretos, nunca en Git.

## Propuestas de apoyo con IA para administración

No se integra ningún servicio de IA ni se envían datos fuera del equipo. Posibles mejoras futuras:

- Un asistente local, opcional y de solo lectura que resuma estados/eventos ya autorizados, cite sus IDs y horas de recepción, y explique la cobertura parcial.
- Ayuda contextual para revisar calidad de telemetría, huecos del colector y cambios de ubicación; solicitar confirmación humana y mantener toda acción administrativa en las APIs/auditoría actuales.
- Redactar avisos informativos a partir de plantillas locales, sin recomendaciones de evacuación ni predicción sísmica.

Para preservar privacidad: ejecutar modelos localmente o no usar modelo; no incorporar credenciales, coordenadas ni diagnósticos a prompts remotos; filtrar por rol/sector antes de cualquier resumen; desactivar por defecto y no permitir que IA active alarmas, modifique firmware o sustituya criterios oficiales.

## Inicio rápido con XAMPP (Windows)

Si prefieres Apache y MariaDB tradicionales, coloca el repositorio en `C:\\xampp\\htdocs\\DashboardSismoAlert`, inicia Apache y MySQL desde el panel de XAMPP, importa `xampp/install.sql` en phpMyAdmin, copia `backend/config/xampp.example.php` como `backend/config/xampp.local.php` y crea el primer administrador con el procedimiento de [instalación XAMPP](xampp/README.md). Después abre `http://localhost/DashboardSismoAlert/`. Para el enlace ESP32 (colector con detección `AUTO` y hot-plug), las notificaciones FCM y la app móvil por ngrok, sigue esa misma guía. Este modo HTTP está limitado a localhost y no debe exponerse a la red.

## Demostración explícita

Desactivada por defecto. Para habilitarla exclusivamente en desarrollo:

```sh
docker compose -f compose.yaml -f deploy/demo.yaml up -d
```

En XAMPP la plantilla deja la opción «Simulación» desactivada por defecto; puede habilitarse manualmente solo para pruebas locales. Selecciona un escenario desde el menú lateral; los datos y eventos están etiquetados, acotados y solo en memoria del navegador. No se ingieren automáticamente en MySQL ni se envían comandos al hardware. Al detener la simulación se descartan gráfica y avisos. Para deshabilitarla, cambia `DEMO_ENABLED` a `false` en `backend/config/xampp.local.php`. Para deshabilitar:

```sh
docker compose up -d
```

## Comprobaciones

```sh
npm test                       # estados, vigencia, colas, cambios de modo
npm run build                  # estáticos y gzip; límite 200 KiB
npm run package:embedded        # cabecera PROGMEM, sin firmware inventado
npm run test:integration        # stack separado sismoalert-test, HTTPS + MySQL reales
npm run test:browser            # Chromium del host; CA local confiable requerida
```

La suite de integración reinicializa **solo** la base del proyecto Docker `sismoalert-test`. No la apunte a una instalación operativa. La suite del navegador también crea cuentas de prueba de contraseña aleatoria en ese proyecto, sin publicarlas. Ejecute las suites de integración y navegador en secuencia, porque la primera reinicializa sus datos y prueba una caída de MySQL. Para detener únicamente las pruebas: `docker compose -p sismoalert-test -f compose.yaml -f deploy/test.yaml stop`.

Resultados y límites: [reporte de pruebas](docs/test-report.md). Los 30 minutos del ensayo unitario son tiempo sintético; no se presentan como una sesión física de 30 minutos.

## Estructura

- `web/`: archivos finales servibles por el receptor, sin PHP ni acceso a MySQL.
- `backend/`: API, migración, utilidades locales de administración y retención.
- `deploy/`: TLS, Compose de pruebas/demo y operación del equipo de apoyo.
- `tests/`: pruebas de dominio, HTTP/roles/MySQL y navegador.
- `tools/`: instalación, construcción, empaquetado, lector serial USB con detección PnP independiente del orden (`serial-reader.ps1`) y recolector (`esp32-collector.php`).
- `firmware/`: firmware completo **SismoAlert Integral V3** (`SismoAlert_Integral_V3_Emisor/` y `SismoAlert_Integral_V3_Receptor/` con protocolo V3 de 104 bytes, panel embebido y mapa offline) y notas base en `firmware/README.md`.
- `mobile/`: app Android Flutter con interfaz minimalista (blanco, azul marino y amarillo) para estado, alarma, vibración, notificación, evacuación, historial local de alertas e info; consulta `GET /api/public/status`, recibe FCM y usa WebSocket en primer plano. Su manual está en `mobile/MANUAL_COMPILACION.md`.
- `ws/`: servicio Node independiente que retransmite solo el estado público por WSS a clientes en primer plano; no mantiene peticiones PHP abiertas ni lee tablas privadas.
- `docs/push-websocket.md`: configuración de Firebase, secretos, endpoints de token, outbox/worker, WSS, pruebas, modelo de amenaza y limitaciones.
- `xampp/`: esquema SQL (`install.sql`) y guía de despliegue en Apache/MariaDB con Windows (`README.md`).
- `docs/specification.md`: especificación original entregada por el usuario.
- `docs/serial-ndjson.md`: contrato estable de la salida serial USB del receptor (NDJSON) y estados de conexión.
- `docs/test-serial.md`: instrucciones de prueba del enlace serial con los 11 criterios de aceptación.

[Contrato API](docs/api-v1.md) · [Push y WebSocket](docs/push-websocket.md) · [Serial NDJSON](docs/serial-ndjson.md) · [Pruebas del enlace serial](docs/test-serial.md) · [App móvil](mobile/MANUAL_COMPILACION.md) · [Instalación y TLS](deploy/local-server.md) · [Copias y restauración](deploy/backup-restore.md) · [Plan de pruebas físicas](docs/test-plan.md)
