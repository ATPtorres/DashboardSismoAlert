# Instalación rápida en XAMPP (Windows)

Esta modalidad sirve el mismo panel y la misma API PHP desde Apache + MariaDB incluidos en XAMPP. No necesita Docker, Node, Bash ni certificados para ejecutarse en localhost. Mantén el despliegue Docker como alternativa.

## Requisitos

- XAMPP para Windows con Apache, PHP y MariaDB.
- Extensiones PHP `pdo_mysql` y `argon2id` disponibles. Comprueba con `C:\\xampp\\php\\php.exe -m`.
- El puerto 80 libre para Apache y el 3306 libre para MariaDB.

## Instalación

1. Descarga/clona este repositorio dentro de `C:\\xampp\\htdocs\\DashboardSismoAlert`. No cambies la estructura de carpetas.
2. Abre el panel de XAMPP e inicia **Apache** y **MySQL**.
3. Entra a [phpMyAdmin](http://localhost/phpmyadmin), selecciona **Importar** y carga `xampp/install.sql`. En esta revisión crea la base `sismoalert` con el esquema completo (migraciones 001–007): tablas, índices, alerta manual, push, ubicación auditable, incidentes y actividad de cuentas. Si vienes de una instalación anterior, **no reimportes** `install.sql`: aplica solo las migraciones que falten según la tabla `schema_migrations` (`002.sql`–`007.sql`, cada una una sola vez; la `007.sql` añade `users.last_login_at` y no es idempotente). Para push, añade `PUSH_TOKEN_KEY` y las credenciales FCM en `backend/config/xampp.local.php` (no versionado); sin ellas la app sigue con sondeo/WebSocket.
4. Copia `backend/config/xampp.example.php` como `backend/config/xampp.local.php`. Por defecto usa el usuario `root` sin contraseña, que es la configuración inicial habitual de XAMPP. Si tu MariaDB tiene contraseña, actualiza `MYSQL_PASSWORD`. Para un equipo compartido, crea un usuario MariaDB exclusivo y limita su acceso a localhost; no uses root.
5. Abre [http://localhost/DashboardSismoAlert/](http://localhost/DashboardSismoAlert/).

La configuración local está excluida de Git. No publiques `xampp.local.php`, contraseñas ni copias de la base.

## Crear el primer administrador

Abre PowerShell en la carpeta del proyecto y ejecuta:

```powershell
$secure = Read-Host "Contraseña (mínimo 12 caracteres)" -AsSecureString
$ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
  $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
  $plain | & "C:\\xampp\\php\\php.exe" ".\\backend\\bin\\admin.php" bootstrap "admin"
  if ($LASTEXITCODE -ne 0) { throw "No se pudo crear el administrador" }
} finally {
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
  Remove-Variable plain, secure -ErrorAction SilentlyContinue
}
```

Cambia `admin` por el nombre que quieras. La contraseña no se escribe en el historial ni se muestra al escribirla. El bootstrap solo funciona si la tabla de usuarios está vacía.

## Conectar SismoAlert Integral V3 (ESP32)

La integración conserva el panel HTTP que ya sirve el receptor en `http://192.168.4.1/`, pero el enlace **principal** entre el receptor y el Dashboard es ahora el **cable USB serial** (NDJSON a 115200 baudios). El PC lee el puerto con `tools/serial-reader.ps1`, que detecta el adaptador por PnP aunque el colector arranque antes de conectarlo, y lo reabre si se desenchufa, se reenchufa o cambia de puerto USB. Consulta `/api/estado` por Wi-Fi solo como **respaldo automático** cuando no llega telemetría USB. El firmware, el protocolo ESP-NOW, los LED y el buzzer no se modifican. Contrato completo en [`docs/serial-ndjson.md`](../docs/serial-ndjson.md).

1. Conecta el receptor al PC por su cable USB. Aparece como un puerto COM (por ejemplo `COM6`, *Silicon Labs CP210x USB to UART Bridge*) y el lector lo detecta solo, incluso si arrancaste el colector antes de enchufarlo o si lo mueves a otro puerto USB. La conexión a la Wi-Fi `SismoAlert_Offline` (canal 6) solo es necesaria si quieres tener disponible el respaldo automático y el panel local del ESP32 en `http://192.168.4.1/`.
2. Asegúrate de que `backend/config/xampp.local.php` tenga `'DEMO_ENABLED' => 'false'`.
3. Abre PowerShell en la raíz del repositorio y aprovisiona el gateway y el nodo:
   ```powershell
   .\tools\provision-esp32.ps1
   ```
   El script registra un gateway REAL `esp32-receptor-v3`, sector `S01`, nodo `1`, y genera un token aleatorio. Copia la línea `DEVICE_TOKEN` que muestra.
4. Pega ese token en `backend/config/xampp.local.php`:
   ```php
   'DEVICE_TOKEN' => 'PEGA_AQUI_EL_TOKEN_GENERADO',
   ```
   No compartas ese archivo ni subas el token a GitHub. Comprueba también `ESP32_STATE_URL` y `COLLECTOR_INGEST_URL`; los valores de plantilla sirven para la ruta XAMPP indicada en esta guía.
5. Inicia el recolector en otra ventana de PowerShell:
   ```powershell
   C:\\xampp\\php\\php.exe .\\tools\\esp32-collector.php
   ```
   Arranca en modo `serial` (principal) con respaldo WiFi automático tras 8 s sin datos; puedes forzar el modo antiguo con `--source http`. Mantén esa ventana abierta. En modo `AUTO` el lector reescanea cada ~3 s: puedes desenchufar/reenchufar el receptor o cambiarlo de puerto USB durante la demo sin reiniciar el colector. **No abras a la vez el Monitor serie de Arduino IDE en el mismo COM:** el puerto es exclusivo. Consulta `http://localhost/DashboardSismoAlert/`, inicia sesión como administrador y abre el panel: la franja superior muestra el estado de conexión del enlace y las tarjetas muestran el estado del receptor, la última telemetría, RSSI e intensidad. Al llegar la primera muestra nueva, el estado y las gráficas mostrarán telemetría REAL y los eventos confirmados se guardarán en MySQL.
6. Si reinicias el PC o quieres iniciar el recolector automáticamente, crea una tarea al iniciar sesión (una sola instancia):
   ```powershell
   $action  = New-ScheduledTaskAction -Execute 'C:\xampp\php\php.exe' -Argument 'C:\xampp\htdocs\DashboardSismoAlert\tools\esp32-collector.php' -WorkingDirectory 'C:\xampp\htdocs\DashboardSismoAlert'
   $trigger = New-ScheduledTaskTrigger -AtLogOn
   Register-ScheduledTask -TaskName 'SismoAlert Collector' -Action $action -Trigger $trigger
   ```
   Si usas notificaciones push, crea otra tarea equivalente para `backend\bin\push-worker.php` con el nombre `SismoAlert Push Worker`.

### Qué verás en el Dashboard

- **Franja de conexión** con los cinco estados: `SIN DISPOSITIVO`, `CONECTADO`, `RECIBIENDO TELEMETRÍA`, `SIN DATOS`, `ERROR DE COMUNICACIÓN`, más el puerto y la fuente activa (USB o respaldo WiFi).
- **Estado del receptor:** `NORMAL`, `REFERENCIA`, `ALERTA`, `ERROR_SENSOR` o `SIN_ENLACE`.
- **Última telemetría:** fecha y hora de recepción, RSSI en dBm y intensidad de vibración en g.
- **Alerta general (solo administrador):** los botones `ACTIVAR ALERTA GENERAL` y `FINALIZAR ALERTA` guardan un evento real en el historial y hacen que `GET /api/public/status` devuelva `{"estado":"ALERTA"}`.
- **Historial y gráficas:** filtros por tipo/fecha, exportación CSV, gráfica de aceleración e intensidad (umbral 0,12 g) y eventos recientes.

La API pública preparada para futuros integradores es `GET http://localhost/DashboardSismoAlert/api/public/status` y solo devuelve `{"estado":"NORMAL"}` o `{"estado":"ALERTA"}`.

El recolector consulta el endpoint V3 cada 250 ms, pero solo inserta una fila por secuencia nueva. La ingestión de telemetría de alta frecuencia no genera una fila de auditoría por muestra; se conserva auditoría para eventos y acciones administrativas, evitando que la tabla de auditoría crezca cuatro registros por segundo; los reintentos de la misma secuencia son idempotentes. La edad de la última muestra se calcula desde la hora de ingesta del servidor y caduca a los 2,5 s. El campo `receivedAtGatewayUptimeMs` queda en cero porque este firmware no expone el uptime del receptor; `emitterUptimeMs` conserva el reloj monotónico real del emisor. No se inventa una fecha UTC de medición.

El firmware V3 entrega el contador del último evento, no un flujo completo de todos los eventos históricos. Por eso, si el PC/recolector permanece apagado durante varias transiciones, el historial de MySQL puede quedar incompleto; el CSV y anillo local del receptor se conservan como evidencia complementaria. La ingestión no confirma el funcionamiento físico del buzzer: ese comportamiento sigue siendo autónomo en el ESP32.

## Notificaciones push con la app móvil (FCM)

La app recibe avisos con la pantalla en segundo plano o cerrada mediante Firebase Cloud Messaging (FCM). El sondeo cada 5 s y el WebSocket solo funcionan con la app abierta; FCM es el canal para segundo plano/terminada.

1. En [Firebase Console](https://console.firebase.google.com) crea un proyecto y una app Android con el package exacto `com.sismoalert.sismoalert_mobile`.
2. Descarga `google-services.json` y colócalo en `mobile/android/app/google-services.json`. Está excluido de Git.
3. En **Configuración del proyecto → Cuentas de servicio → Generar nueva clave privada**, descarga el JSON y añade los valores a `backend/config/xampp.local.php` (nunca a Git):
   ```php
   'FIREBASE_PROJECT_ID'     => 'mi-proyecto',
   'FIREBASE_CLIENT_EMAIL'   => 'firebase-adminsdk-xxxxx@mi-proyecto.iam.gserviceaccount.com',
   'FIREBASE_PRIVATE_KEY_ID' => '...',
   'FIREBASE_PRIVATE_KEY'    => "-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n",
   'PUSH_TOKEN_KEY'          => '64 caracteres hexadecimales (32 bytes)',
   ```
   `PUSH_TOKEN_KEY` cifra los tokens FCM en reposo. Puedes generar una con:
   ```powershell
   -join (1..32 | ForEach-Object { '{0:x2}' -f (Get-Random -Maximum 256) })
   ```
4. Recompila el APK. Con `google-services.json` presente no hacen falta defines `FIREBASE_*`:
   ```powershell
   cd C:\xampp\htdocs\DashboardSismoAlert\mobile
   flutter build apk --release --dart-define=API_BASE_URL=https://<dominio-o-IP>/DashboardSismoAlert --dart-define=WS_ENABLED=false
   ```
5. Inicia el worker y mantenlo corriendo (o crea la tarea programada descrita arriba):
   ```powershell
   C:\xampp\php\php.exe C:\xampp\htdocs\DashboardSismoAlert\backend\bin\push-worker.php
   # Prueba puntual de la cola:
   C:\xampp\php\php.exe C:\xampp\htdocs\DashboardSismoAlert\backend\bin\push-worker.php --once
   ```
6. Instala el APK, abre la app y acepta el permiso de notificaciones (Android 13+). Debe aparecer una fila en `device_tokens`. Si la app ya estaba instalada con otra URL, cámbiala en **Info → Servidor** o desinstala antes.
7. Desde el dashboard activa una alerta manual y finalízala con la app cerrada: deben llegar dos notificaciones. En **Info → Notificaciones → Prueba** puedes enviar una solo a ese teléfono.

FCM es de mejor esfuerzo: depende de Internet, del ahorro de batería/Doze y de las políticas del fabricante. Un *force-stop* desde Ajustes impide la entrega hasta reabrir la app; deslizar desde recientes sí entrega. El servidor necesita salida HTTPS a `fcm.googleapis.com`. Las credenciales y `google-services.json` no se versionan.

## App móvil por ngrok sin romper el enlace local

El backend exige que el `Host` coincida con `APP_ORIGIN`. Si `APP_ORIGIN` es `http://localhost`, el colector y el dashboard local funcionan, pero el móvil entra por otro dominio HTTPS. La solución es dejar `APP_ORIGIN` en local y permitir el dominio del túnel como origen adicional:

1. Arranca el túnel reescribiendo el `Host` a localhost:
   ```powershell
   ngrok http 80 --host-header=localhost
   ```
2. Añade el dominio a `backend/config/xampp.local.php` (sin ruta; puedes separar varios con comas):
   ```php
   'APP_ORIGIN'     => 'http://localhost',
   'APP_ORIGIN_ALT' => 'https://<subdominio>.ngrok-free.dev',
   ```
   No cambies `APP_ORIGIN` a ngrok: el colector por loopback dejaría de poder ingerir y el dashboard local fallaría.
3. Compila/instala el APK. El valor por defecto ya apunta a
   `https://stubble-earflap-upside.ngrok-free.dev/DashboardSismoAlert` y, en
   dominios ngrok, usa solo sondeo (el WebSocket interno no se publica). Si el
   dominio del túnel cambia, fíjalo al compilar:
   ```powershell
   flutter build apk --release --dart-define=API_BASE_URL=https://<dominio>/DashboardSismoAlert
   ```
4. Usa el dashboard en `http://localhost/DashboardSismoAlert/` (proyector) y la app por el dominio ngrok. La app solo consulta estado y registra su token; el login de administrador se recomienda hacerlo en local.

`APP_ORIGIN_ALT` solo amplía los orígenes aceptados para mutaciones (`Origin`); el chequeo de `Host` sigue atado a `APP_ORIGIN`. Por eso el túnel debe usar `--host-header=localhost`. No abras el puerto 80 a Internet más allá del túnel temporal y detén ngrok al terminar.

## Simulación del dashboard

La plantilla `xampp.example.php` deja el modo **Simulación** desactivado por defecto; puedes habilitarlo manualmente solo para pruebas locales. Tras iniciar sesión o abrir el panel, espera a que cargue el estado y selecciona **Simulación** en el menú lateral. Permite probar reposo, anomalía, falla de sensor, pérdida de enlace, calibración, perfil no válido y espera de datos. Son valores sintéticos generados en el navegador: no proceden del MPU6050/ESP32, no activan LEDs ni buzzer, no se envían al backend y no se guardan en MySQL. Para ocultar la opción, cambia `DEMO_ENABLED` a `false` en `xampp.local.php`.

## Uso y límites

- URL local: `http://localhost/DashboardSismoAlert/`.
- Para detenerlo, detén Apache y MySQL desde XAMPP.
- La API solo acepta HTTP cuando el `Host` es localhost/loopback. Para el móvil por ngrok se mantiene `APP_ORIGIN=http://localhost` y el túnel reescribe el `Host` con `--host-header=localhost`; `APP_ORIGIN_ALT` solo añade el `Origin` del túnel para las mutaciones. No publiques el puerto 80 directamente en la LAN ni en Internet.
- Para uso en red, conserva HTTPS y configura certificados válidos.
- La demostración continúa desactivada por defecto. La integración V3 usa el recolector PHP descrito arriba; no se flashea ni altera el firmware.
- FCM es de mejor esfuerzo y no sustituye las alarmas oficiales ni la señalización física del receptor. El dashboard local sigue funcionando sin Internet; el móvil en segundo plano/terminada depende de Google FCM y de la red.
- Para restablecer la contraseña de un usuario usa el comando CLI existente `backend/bin/admin.php reset-password NOMBRE`, pasando la contraseña por stdin.
- XAMPP distribuye MariaDB en lugar de Oracle MySQL. La migración usa sintaxis compatible con MariaDB 10.11 y MySQL 8.

## Solución de problemas

- **Apache no inicia:** revisa que el puerto 80 no esté ocupado (IIS/World Wide Web Publishing Service suele reservarlo).
- **MySQL no inicia:** revisa que no exista otro servicio MariaDB/MySQL usando el 3306.
- **No conecta a la base:** confirma que importaste `xampp/install.sql`, que el servicio MySQL está activo y que los datos de `xampp.local.php` coinciden.
- **Error Argon2id:** instala una versión actual de XAMPP/PHP que exponga Argon2id; no se rebaja el algoritmo de hash de contraseñas.
- **Error 404 en API:** confirma que `.htaccess` se encuentra en la raíz del proyecto y que Apache permite `AllowOverride All` para `htdocs`.
- **El colector no detecta el ESP32 tras arrancar sin él:** es el comportamiento correcto durante 1–3 s; en `AUTO` reescanea cada ~3 s. Si persiste, revisa el driver CP210x/CH340, cierra el Monitor serie de Arduino IDE y confirma que no haya un `.local/serial-port.json` con otro puerto. Como último recurso fija `'SERIAL_PORT' => 'COMx'`.
- **El móvil no registra el token (`403 ORIGIN_REJECTED`):** el arranque de ngrok debe incluir `--host-header=localhost` y el dominio exacto debe estar en `APP_ORIGIN_ALT`. No cambies `APP_ORIGIN` a ngrok.
- **No llegan notificaciones push:** verifica que el worker esté corriendo, que `FIREBASE_*` y `PUSH_TOKEN_KEY` estén completos, que la app tenga permiso de notificaciones y que `device_tokens` tenga la instalación. El *force-stop* de Android bloquea la entrega; el ahorro de batería puede retrasarla.
- **Faltan tablas de incidentes o `users.last_login_at` en una instalación antigua:** aplica una sola vez `backend/migrations/007.sql` (y `005.sql` si falta el índice de telemetría); no reimportes `install.sql` sobre datos existentes.

Documentación oficial: [FAQ de XAMPP para Windows](https://www.apachefriends.org/es/faq_windows.html).
