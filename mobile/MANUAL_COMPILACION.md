# SismoAlert Mobile · Manual de compilación y operación

Aplicación Flutter para usuarios del edificio. Muestra el estado del sistema,
activa alarmas visuales, vibración y sonido, y presenta la ruta de evacuación.
Consulta **siempre** `GET /api/public/status` del Dashboard como fuente
autoritativa y respaldo; además recibe **notificaciones FCM** con la app en
segundo plano/terminada y un **WebSocket solo en primer plano** para acelerar
la actualización. No se conecta al ESP32, no tiene login, registro ni
recuperación de contraseña.

---

## 1. Requisitos

| Herramienta | Versión recomendada | Notas |
| --- | --- | --- |
| Flutter SDK | 3.22 o superior (stable) | Incluye Dart 3.4+ |
| Android SDK | Platform 34, Build-Tools 34 | Vía Android Studio o command-line tools |
| JDK | 17 (21 también funciona) | Requerido por Android Gradle Plugin 8.x |
| Dispositivo/emulador | Android 6.0+ (API 23) | Recomendado Android 8+ |

Comprueba el entorno:

```bash
flutter doctor -v
flutter doctor --android-licenses
```

Todas las dependencias son paquetes públicos de pub.dev. FCM es opcional: si no
se configura Firebase, la app sigue operando con sondeo y WebSocket.

---

## 2. Estructura del proyecto

```
mobile/
├─ lib/
│  ├─ main.dart                 Arranque: notificaciones, controlador y UI
│  ├─ app.dart                  MaterialApp
│  ├─ config.dart               URL por defecto y tiempos
│  ├─ theme.dart                Colores y tipografía
│  ├─ models/                   SystemState, StoredStatus, PushUpdate, LiveUpdate
│  ├─ services/                 API, push FCM, WebSocket, almacenamiento, notificaciones, alarma, vibración
│  ├─ controller/               Sondeo cada 5 s, WebSocket, push y control de alarma
│  └─ ui/                       Pantallas: estado, alarma, evacuación, info
├─ assets/
│  ├─ audio/alarm.wav           Sonido de alarma local (reemplazable)
│  └─ images/plano_evacuacion_ulat.jpg Plano real de evacuación de la ULAT
├─ android/
│  ├─ app/src/main/AndroidManifest.xml   Permisos y actividad
│  ├─ app/src/main/kotlin/.../MainActivity.kt   Vibración nativa
│  └─ app/src/main/res/         Iconos, sonido de notificación y estilos
├─ tool/
│  ├─ generate_alarm.mjs        Regenera alarm.wav
│  └─ generate_icons.mjs        Regenera iconos de lanzador
└─ pubspec.yaml
```

---

## 3. Preparación

Desde la carpeta `mobile/`:

```bash
flutter pub get
```

Si Flutter indica que faltan archivos de plataforma o que el wrapper de Gradle
no existe, ejecuta una vez:

```bash
flutter create . --platforms=android --org com.sismoalert --project-name sismoalert_mobile
```

> Ese comando puede regenerar `android/`. Conserva las personalizaciones de este
> repositorio (permisos del `AndroidManifest.xml`, `MainActivity.kt`,
> `res/raw/alarm.wav`, `res/drawable/ic_stat_sismo.xml` y el desugaring en
> `android/app/build.gradle`). Si se sobrescriben, vuelve a copiarlas.

---

## 4. Dirección del servidor (API)

La app necesita la URL base del Dashboard. Hay dos formas y se combinan:

1. **Fijarla al compilar** con `--dart-define=API_BASE_URL=...` (recomendado):
   la app abre directo en la pantalla principal.
2. **Cambiarla en la app**: pestaña **Info → Cambiar servidor**. Se guarda en el
   dispositivo y tiene prioridad sobre el valor de compilación.

Ejemplo válido: `https://stubble-earflap-upside.ngrok-free.dev/DashboardSismoAlert`
(valor por defecto del APK), `https://sismoalert.midominio.com` o
`https://192.168.1.50:8443`.

La app añade `https://` si omites el esquema y quita la barra final.

---

## 5. Requisito del servidor para que el móvil pueda consultar

El backend existente es estricto (no se modifica el dashboard ni el firmware):

- **HTTPS obligatorio** para clientes que no son `localhost`/`127.0.0.1`.
  Un móvil en la LAN nunca puede usar `http://`; responde `403 HTTPS_REQUIRED`.
- **Host exacto**: el encabezado `Host` debe coincidir con el origen configurado
  en `APP_ORIGIN`. Si no coincide responde `403 HOST_REJECTED`.
- `APP_ORIGIN` debe ser exactamente el origen HTTPS que usa el móvil, por ejemplo
  `https://sismoalert.midominio.com` o `https://192.168.1.50:8443`.
- El certificado TLS debe ser **de confianza para el dispositivo** (CA pública o
  CA de la organización instalada como raíz del sistema). Flutter usa su propio
  motor TLS, por lo que instalar una CA de usuario "normal" no siempre basta.

Pasos típicos:

1. Publicar el Dashboard por HTTPS accesible desde la red del edificio (el mismo
   stack `deploy/` o un proxy inverso TLS delante de Apache/PHP).
2. Ajustar `backend/config/xampp.local.php`:
   ```php
   'APP_ORIGIN' => 'https://192.168.1.50:8443', // el origen REAL del móvil
   ```
   (o la variable de entorno `APP_ORIGIN` en Docker).
3. Asegurar que PHP vea la petición como HTTPS (`$_SERVER['HTTPS'] = on`). Con
   terminación TLS en Apache esto es automático; con un proxy inverso, haz que el
   proxy reenvíe `X-Forwarded-Proto: https` y que Apache/PHP lo traduzca a
   `HTTPS=on`.
4. Verificar desde otro equipo de la red:
   ```bash
   curl --fail https://192.168.1.50:8443/api/public/status
   # Debe responder: {"estado":"NORMAL"} (o ALERTA / SIN_ENLACE / ...)
   ```
5. Confirmar que el certificado es válido para el dispositivo (sin `-k`).

> Para pruebas de laboratorio con certificado autofirmado existe un escape
> **solo de depuración**: compilar con `--dart-define=ALLOW_BAD_CERTS=true`.
> Se ignora por completo en release; no lo uses en producción.

### 5.1 Notificaciones FCM (segundo plano/terminada)

La app usa `firebase_core` + `firebase_messaging`. El backend envía por FCM
HTTP v1; la app **nunca** contiene credenciales de la cuenta de servicio.

1. Crear un proyecto Firebase y una app Android con el mismo `applicationId`
   del proyecto (`com.sismoalert.sismoalert_mobile`).
2. Descargar `google-services.json` y colocarlo **solo** en
   `mobile/android/app/google-services.json`. No se versiona.
3. Alternativa sin ese archivo: compilar con defines públicos:

   ```bash
   flutter build apk --release \
     --dart-define=API_BASE_URL=https://192.168.1.50:8443 \
     --dart-define=FIREBASE_API_KEY=... \
     --dart-define=FIREBASE_APP_ID=... \
     --dart-define=FIREBASE_MESSAGING_SENDER_ID=... \
     --dart-define=FIREBASE_PROJECT_ID=... \
     --dart-define=FIREBASE_STORAGE_BUCKET=...
   ```

4. En el servidor, configurar `FIREBASE_PROJECT_ID`, `FIREBASE_CLIENT_EMAIL`,
   `FIREBASE_PRIVATE_KEY_ID`, `FIREBASE_PRIVATE_KEY`, `PUSH_TOKEN_KEY` y
   ejecutar el worker `backend/bin/push-worker.php`. Ver
   [`docs/push-websocket.md`](../docs/push-websocket.md).
5. En Android 13+ aceptar el permiso de notificaciones. Si se deniega, la app
   sigue con sondeo/WebSocket y lo indica en Info.
6. Si el backend queda en local (`APP_ORIGIN=http://localhost`) y la app entra
   por ngrok, arranca `ngrok http 80 --host-header=localhost` y añade el dominio
   exacto en `APP_ORIGIN_ALT` de `backend/config/xampp.local.php`. Sin ese origen
   adicional, el registro del token (un POST) responde `403 ORIGIN_REJECTED`.
   No cambies `APP_ORIGIN` al dominio del túnel: romperías el colector local del
   ESP32. Véase [`../xampp/README.md`](../xampp/README.md).

Con `google-services.json` presente, el plugin de Gradle aplica la configuración
y no hace falta pasar `FIREBASE_*` por `--dart-define` (esos defines son la
alternativa cuando no se usa el archivo).

Canales: `sismoalert_alarm_v1` (máxima importancia, alarma) y
`sismoalert_info_v1` (estado normal, sin sonido). El icono es
`@drawable/ic_stat_sismo` y el color `@color/brand_navy`.

### 5.2 WebSocket en primer plano

El servicio `ws/` retransmite solo `{estado, receivedAt}` y no sustituye al
sondeo. La app se conecta con la app en primer plano a `WS_URL`; si no se
define, deduce `wss://<host-de-API>:8444/ws`.

```bash
--dart-define=WS_URL=wss://192.168.1.50:8444/ws
# o desactivarlo (el sondeo sigue):
--dart-define=WS_ENABLED=false
```

Requisitos:

- Certificado WSS válido para el nombre/IP usado por el móvil y CA instalada.
  `.local/tls/server.crt` de desarrollo solo cubre `localhost`/`127.0.0.1`.
- El servicio consulta la API por HTTPS; `STATUS_HOST` debe coincidir con el
  `Host` público de `APP_ORIGIN` (por defecto `localhost:8443`).
- En despliegues reales, publicar `ws` detrás de un proxy TLS; no abrir el
  puerto interno a Internet.

Para publicar Dashboard, API y WebSocket con un único dominio ngrok, sigue
[`../deploy/ngrok.md`](../deploy/ngrok.md). El script de esa guía compila el
APK con las URLs públicas correctas; no abras el puerto 8444 directamente en
ngrok.

---

## 6. Compilar los APK

Siempre con la URL real del servidor:

```bash
# Debug (instalable, con logs)
flutter build apk --debug --dart-define=API_BASE_URL=https://192.168.1.50:8443

# Release (firmado con la clave de depuración por defecto)
flutter build apk --release --dart-define=API_BASE_URL=https://192.168.1.50:8443

# Release con WebSocket explícito y opciones Firebase por defines
flutter build apk --release \
  --dart-define=API_BASE_URL=https://192.168.1.50:8443 \
  --dart-define=WS_URL=wss://192.168.1.50:8444/ws \
  --dart-define=FIREBASE_API_KEY=... \
  --dart-define=FIREBASE_APP_ID=... \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=... \
  --dart-define=FIREBASE_PROJECT_ID=...
```

Salidas:

- Debug: `build/app/outputs/flutter-apk/app-debug.apk`
- Release: `build/app/outputs/flutter-apk/app-release.apk`

Opcional, APK por arquitectura (más liviano):

```bash
flutter build apk --release --split-per-abi --dart-define=API_BASE_URL=https://...
```

Ejecutar en un dispositivo conectado sin generar APK:

```bash
flutter run --dart-define=API_BASE_URL=https://192.168.1.50:8443
```

Instalar el APK generado:

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Comprobar la URL que realmente usa el APK: pestaña **Info → Servidor**.

---

## 7. Firmar release con tu propia clave (opcional)

El proyecto firma el release con la clave de depuración para que sea instalable.
Para distribuir formalmente:

```bash
keytool -genkey -v -keystore sismoalert-upload.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias sismoalert
```

Crea `android/key.properties` (no lo subas a Git):

```properties
storePassword=TU_CLAVE
keyPassword=TU_CLAVE
keyAlias=sismoalert
storeFile=../sismoalert-upload.jks
```

y reemplaza en `android/app/build.gradle` el `signingConfig = signingConfigs.debug`
por un `signingConfigs.release` que lea ese archivo. Después:

```bash
flutter build appbundle --release --dart-define=API_BASE_URL=https://...
```

---

## 8. Comportamiento de la app

- **Consulta `GET /api/public/status` cada 5 segundos** (timeout 4 s), al volver
  a primer plano y al abrir una notificación. Es la fuente autoritativa y el
  respaldo permanente.
- **Vigencia:** la API informa fuente, hora de recepción, edad de muestra y
  umbral de caducidad. La app distingue telemetría reciente de antigua; una
  desconexión conserva el último estado conocido con una advertencia, nunca
  como confirmación actual. Una alerta manual se etiqueta con su propia hora,
  no con la edad del sensor. `NORMAL` no certifica que el edificio sea seguro.
- **WebSocket de primer plano:** actualiza la UI entre sondeos. Se cierra al
  pasar a segundo plano y reintenta con backoff de 1 s a 30 s. Si falla, el
  sondeo sigue operando.
- **Notificaciones FCM:** con la app en segundo plano/terminada, el sistema
  muestra la notificación. Al abrirla, la app solo reconcilia con la API; no
  aplica el payload como estado nuevo. En primer plano, el mensaje actualiza la
  UI/alarma local sin mostrar una notificación duplicada.
- **Duplicados:** se descartan por `transitionId`, `sequence` y
  `transitionAt`; un push de una transición vieja no reactiva la alarma.
- **Estados y colores**
  - `NORMAL` → verde `#22C55E` · "Todo opera con normalidad."
  - `ALERTA` → rojo `#EF4444` · "Vibración sobre el criterio configurado; no es predicción sísmica ni aviso oficial."
  - `ALERTA_MANUAL` → naranja `#F97316` · "Alerta emitida por administración."
  - `SIN_ENLACE` → gris `#6B7280` · "Sin comunicación con el sistema."
  - Además se toleran `REFERENCIA` (calibrando) y `ERROR_SENSOR` (sensor no
    disponible), y cualquier valor desconocido se muestra como "DESCONOCIDO".
  - El backend representa la alerta manual como `ALERTA` con `source=MANUAL`;
    la app la muestra en naranja y usa su hora de registro, no la edad del sensor.
- **Alarma** (solo `ALERTA` y `ALERTA_MANUAL`):
  - Pantalla completa del color del estado con texto grande e icono pulsante.
  - Sonido local en bucle (`assets/audio/alarm.wav`), sin Internet.
  - Vibración intensa y repetitiva mediante canal nativo (`VibrationEffect`).
  - Notificación de máxima importancia, con intent de pantalla completa y sonido
    propio (`res/raw/alarm.wav`). Mantiene la pantalla encendida durante la alerta.
  - Botón **Silenciar en este dispositivo** detiene sonido/vibración/notificación
    pero mantiene la pantalla roja. Un nuevo tipo de alerta la reactiva.
  - Botón **Cómo evacuar** abre el plano sin detener la alarma.
- **Sin conexión**: se muestra el último estado guardado con aviso de "Sin
  conexión" y su fecha. No se dispara la sirena por un estado almacenado antiguo.
  Al perder el servidor aparece una sola vez por cada interrupción el acceso al
  respaldo Softapp. El icono amarillo de la tarjeta "Sin conexión con el
  servidor" es un botón que vuelve a abrir ese aviso sin reiniciar la app. Si el
  teléfono está en otra Wi-Fi o solo con datos móviles, primero advierte que hay
  que apagar los datos móviles y conectarse a `SismoAlert_Offline`. Conecta el
  teléfono a `SismoAlert_Offline`, desactiva los datos móviles, y abre
  `http://192.168.4.1/?v=3` desde el aviso. El Wi-Fi debe permanecer encendido
  para llegar al ESP32; si Android lo indica, mantén la conexión a la red aunque
  no tenga Internet.
- **Plan offline y simulacro:** en `Evacuar`, configura localmente número de
  emergencias, contacto, descripción textual de ubicación y punto de encuentro.
  Los botones abren el marcador o un borrador de mensaje revisable; no llaman
  directamente, no envían SMS automáticamente y no solicitan GPS. El simulacro
  es una secuencia local y no activa sonido, vibración, push ni llamadas.
- **Pruebas y accesibilidad:** `Info` permite solicitar un push de prueba a esta
  instalación y probar localmente sonido/vibración/notificación por 5 s; son
  pruebas distintas y ninguna cambia el estado real. La recepción FCM se
  confirma al llegar a la app, no solo al encolarse. El interruptor `Texto
  grande` aumenta el mínimo de escala en toda la app.
- **Almacenamiento local**: último estado, última actualización y última alerta
  (SharedPreferences), además del UUID anónimo de instalación y el cursor de
  push. El token FCM no se guarda en claro.
- **Permisos**: Internet, vibración, wake lock, notificaciones, pantalla completa
  y alarmas exactas. En Android 13+ se solicita permiso de notificaciones al
  iniciar; si se deniega, la app sigue con sondeo/WebSocket. En Android 14+ el
  usuario puede necesitar habilitar "pantalla completa" para la app en Ajustes.
  En Android 12+ se solicita una vez "Alarmas y recordatorios" para programar el
  refuerzo crítico a los 45 s; si se deniega, el refuerzo usa una alarma
  inexacta y puede retrasarse por Doze.

> Limitación conocida: FCM y WebSocket son mecanismos de **mejor esfuerzo**. No
> garantizan la entrega ni la puntualidad: dependen de la red, del certificado,
> del permiso de notificaciones, del ahorro de batería/Doze, de que el usuario
> no haya forzado la detención y de las políticas del fabricante. El sondeo cada
> 5 s solo funciona con la app ejecutándose. Para alertas críticas se requieren
> las alarmas oficiales, la señalización física del receptor y un plan de
> evacuación; esta app no sustituye esos canales.

---

## 9. Reemplazar recursos

- **Plano de evacuación**: sustituye `assets/images/plano_evacuacion_ulat.jpg`
  por el plano real (PNG/JPG). Si cambias de nombre o formato, actualiza también
  `pubspec.yaml` y la ruta en `lib/ui/evacuation_view.dart`. Luego `flutter pub
  get` y recompila.
- **Sonido de alarma**: reemplaza `assets/audio/alarm.wav` **y** copia el mismo
  archivo a `android/app/src/main/res/raw/alarm.wav` (formato WAV, mono, para el
  canal de notificaciones). Recompila.
- **Regenerar los assets de ejemplo** (opcional):
  ```bash
  node tool/generate_alarm.mjs
  node tool/generate_icons.mjs
  cp assets/audio/alarm.wav android/app/src/main/res/raw/alarm.wav
  ```

---

## 10. Solución de problemas

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `403 HOST_REJECTED` | `Host` no coincide con `APP_ORIGIN` | Igualar `APP_ORIGIN` al origen exacto usado por el móvil |
| `403 HTTPS_REQUIRED` | Petición HTTP desde la LAN | Servir por HTTPS; HTTP solo se acepta en loopback |
| Error de certificado TLS | CA no confiable en el dispositivo | Certificado de CA pública o CA corporativa instalada como raíz |
| La app muestra "Sin conexión" siempre | URL incorrecta o red sin alcance | Revisar `Info → Servidor` y `curl` del origen |
| Gradle pide otro `compileSdk`/AGP | Flutter más nuevo que el scaffolding | Subir `compileSdk`/`targetSdk` a 35 y actualizar AGP/Kotlin en `android/`, o regenerar `android/` con `flutter create .` |
| Sin notificación en Android 13+ | Permiso de notificaciones denegado | Ajustes → Apps → SismoAlert → Notificaciones |
| "No configuradas" en Info | Falta `google-services.json` o defines `FIREBASE_*` | Configurar Firebase y recompilar |
| El token no se registra | `PUSH_TOKEN_KEY`, migración 004, HTTPS/Origin | Revisar logs del backend y `POST /api/public/push/token` |
| No llegan pushes con app cerrada | Ahorro de batería, force-stop, canal bloqueado | Revisar ajustes de Android y logs del worker FCM |
| WSS no conecta | URL, certificado/SAN, CA, `STATUS_HOST` | Revisar `WS_URL`, `Info → Actualización en vivo` y logs de `ws` |
| Navegador 403 en WSS | `Origin` fuera de la lista permitida | Añadir el origen exacto a `WS_ALLOWED_ORIGINS` |
| No aparece a pantalla completa con pantalla bloqueada | `USE_FULL_SCREEN_INTENT` restringido (Android 14+) | Ajustes → Apps → SismoAlert → Pantalla completa |
| No vibra | Permiso/perfil de vibración | Verificar `VIBRATE` y que el dispositivo no esté en modo estricto |
| El sonido no suena | Volumen/DND del dispositivo | El sonido usa el canal de alarma; la vibración y la pantalla completa siguen activas |

### Ajustar versiones de Gradle/AGP

El proyecto incluye una combinación probada (Gradle 8.7, AGP 8.3.2, Kotlin 1.9.22,
`compileSdk`/`targetSdk` 34, `minSdk` 23). Si tu Flutter exige otra combinación,
edita:

- `android/gradle/wrapper/gradle-wrapper.properties` (versión de Gradle)
- `android/settings.gradle` (versiones de AGP y Kotlin)
- `android/app/build.gradle` (`compileSdk`, `targetSdk`, desugaring)

El desugaring (`coreLibraryDesugaring` + `desugar_jdk_libs:2.0.4`) es obligatorio
para `flutter_local_notifications`.

---

## 11. Checklist de aceptación

1. La app abre **directo** en la pantalla de estado (sin login ni tutorial).
2. Con el servidor en `NORMAL`, muestra tarjeta verde y "Todo opera con normalidad.".
3. Al cambiar a `ALERTA`, en ≤5 s aparece pantalla completa roja, suena, vibra y
   notifica; al volver a `NORMAL`, la alarma se detiene sola.
4. Con la app en segundo plano/terminada y FCM configurado, llega la
   notificación de alerta; al abrirla se consulta la API y no se muestra una
   alerta vieja como nueva.
5. `ALERTA_MANUAL` (si el backend lo envía) usa naranja y activa alarma.
6. `SIN_ENLACE` se muestra en gris sin activar sirena.
7. Con la red caída, muestra el último estado guardado con aviso y fecha.
8. **Evacuar** muestra el plano con zoom y las instrucciones.
9. **Info** muestra nombre, versión, conexión, última actualización, estado de
   push y permite cambiar el servidor.
10. El APK release instala y funciona en un dispositivo real con HTTPS válido.
11. `flutter analyze` y `flutter test` pasan en el entorno con SDK instalado.
12. El plan personal continúa disponible sin red; llamadas abren el marcador y
    los mensajes requieren revisión/envío explícito.
13. El push de prueba solo llega a la instalación solicitante y no dispara la
    alarma; el test local dura 5 s y el simulacro no usa canales de alerta.

---

## 12. Seguridad

- `ALLOW_BAD_CERTS` solo actúa en compilaciones debug y está pensado para pruebas.
- No se incluyen credenciales. El endpoint público no requiere sesión.
- Las opciones `FIREBASE_*` de compilación son identificadores públicos, no la
  clave privada de la cuenta de servicio. Esa clave vive solo en el servidor.
- El registro de token es anónimo y está limitado por IP/instalación; no hay
  atestación de dispositivo. Ver el modelo de amenaza en
  [`docs/push-websocket.md`](../docs/push-websocket.md).
- No modificar firmware, protocolo ESP-NOW, dashboard ni backend del sistema.
