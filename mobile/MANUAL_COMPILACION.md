# SismoAlert Mobile · Manual de compilación y operación

Aplicación Flutter para usuarios del edificio. Muestra el estado del sistema,
activa alarmas visuales, vibración y sonido, y presenta la ruta de evacuación.
Consume **únicamente** `GET /api/public/status` del Dashboard. No se conecta al
ESP32, no tiene login, registro ni recuperación de contraseña.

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

Todas las dependencias son paquetes públicos de pub.dev; no se usa Firebase ni
servicios en la nube.

---

## 2. Estructura del proyecto

```
mobile/
├─ lib/
│  ├─ main.dart                 Arranque: notificaciones, controlador y UI
│  ├─ app.dart                  MaterialApp
│  ├─ config.dart               URL por defecto y tiempos
│  ├─ theme.dart                Colores y tipografía
│  ├─ models/                   SystemState (estados) y StoredStatus
│  ├─ services/                 API, almacenamiento, notificaciones, alarma, vibración
│  ├─ controller/               Consulta cada 5 s y control de alarma
│  └─ ui/                       Pantallas: estado, alarma, evacuación, info
├─ assets/
│  ├─ audio/alarm.wav           Sonido de alarma local (reemplazable)
│  └─ images/evacuation_map.png Plano de evacuación (reemplazable)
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

Ejemplo válido: `https://sismoalert.midominio.com` o `https://192.168.1.50:8443`.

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

---

## 6. Compilar los APK

Siempre con la URL real del servidor:

```bash
# Debug (instalable, con logs)
flutter build apk --debug --dart-define=API_BASE_URL=https://192.168.1.50:8443

# Release (firmado con la clave de depuración por defecto)
flutter build apk --release --dart-define=API_BASE_URL=https://192.168.1.50:8443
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

- **Consulta `GET /api/public/status` cada 5 segundos** (timeout 4 s) y al volver
  a primer plano.
- **Estados y colores**
  - `NORMAL` → verde `#22C55E` · "Todo opera con normalidad."
  - `ALERTA` → rojo `#EF4444` · "Posible actividad sísmica detectada."
  - `ALERTA_MANUAL` → naranja `#F97316` · "Alerta emitida por administración."
  - `SIN_ENLACE` → gris `#6B7280` · "Sin comunicación con el sistema."
  - Además se toleran `REFERENCIA` (calibrando) y `ERROR_SENSOR` (sensor no
    disponible), y cualquier valor desconocido se muestra como "DESCONOCIDO".
  - El backend actual reporta la alerta manual como `ALERTA` (rojo); la app ya
    soporta `ALERTA_MANUAL` (naranja) si el backend lo devuelve en el futuro.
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
- **Almacenamiento local**: último estado, última actualización y última alerta
  (SharedPreferences).
- **Permisos**: Internet, vibración, wake lock, notificaciones y pantalla completa.
  En Android 13+ se solicita permiso de notificaciones al iniciar. En Android 14+
  el usuario puede necesitar habilitar "pantalla completa" para la app en Ajustes.

> Limitación conocida: sin push ni WebSockets (fuera de alcance por diseño), la
> detección depende de que la app esté ejecutándose. Para alertas garantizadas con
> la app cerrada haría falta un servicio push en una fase futura.

---

## 9. Reemplazar recursos

- **Plano de evacuación**: sustituye `assets/images/evacuation_map.png` por el
  plano real (PNG/JPG). Si usas JPG, actualiza también `pubspec.yaml` y la ruta en
  `lib/ui/evacuation_view.dart`. Luego `flutter pub get` y recompila.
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
4. `ALERTA_MANUAL` (si el backend lo envía) usa naranja y activa alarma.
5. `SIN_ENLACE` se muestra en gris sin activar sirena.
6. Con la red caída, muestra el último estado guardado con aviso y fecha.
7. **Evacuar** muestra el plano con zoom y las instrucciones.
8. **Info** muestra nombre, versión, conexión, última actualización y permite
   cambiar el servidor.
9. El APK release instala y funciona en un dispositivo real con HTTPS válido.

---

## 12. Seguridad

- `ALLOW_BAD_CERTS` solo actúa en compilaciones debug y está pensado para pruebas.
- No se incluyen credenciales. El endpoint público no requiere sesión.
- No modificar firmware, protocolo ESP-NOW, dashboard ni backend del sistema.
