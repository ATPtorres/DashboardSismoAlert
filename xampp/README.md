# Instalación rápida en XAMPP (Windows)

Esta modalidad sirve el mismo panel y la misma API PHP desde Apache + MariaDB incluidos en XAMPP. No necesita Docker, Node, Bash ni certificados para ejecutarse en localhost. Mantén el despliegue Docker como alternativa.

## Requisitos

- XAMPP para Windows con Apache, PHP y MariaDB.
- Extensiones PHP `pdo_mysql` y `argon2id` disponibles. Comprueba con `C:\\xampp\\php\\php.exe -m`.
- El puerto 80 libre para Apache y el 3306 libre para MariaDB.

## Instalación

1. Descarga/clona este repositorio dentro de `C:\\xampp\\htdocs\\DashboardSismoAlert`. No cambies la estructura de carpetas.
2. Abre el panel de XAMPP e inicia **Apache** y **MySQL**.
3. Entra a [phpMyAdmin](http://localhost/phpmyadmin), selecciona **Importar** y carga `xampp/install.sql`. Esto crea la base `sismoalert`, las tablas y los índices optimizados. Si ya tenías una instalación anterior, importa una sola vez `backend/migrations/002.sql` para añadir los índices nuevos, `backend/migrations/003.sql` para `gateway_status` y `manual_alerts`, y `backend/migrations/004.sql` para las tablas de notificaciones push (`device_tokens`, `push_state`, `push_outbox`, `push_deliveries`, `push_rate_limits`). Los archivos son idempotentes y no tocan datos existentes. Para push, añade además `PUSH_TOKEN_KEY` y las credenciales FCM en `backend/config/xampp.local.php` (no versionado); sin ellas la app sigue con sondeo/WebSocket.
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

La integración conserva el panel HTTP que ya sirve el receptor en `http://192.168.4.1/`, pero el enlace **principal** entre el receptor y el Dashboard es ahora el **cable USB serial** (NDJSON a 115200 baudios). El PC lee el puerto con `tools/serial-reader.ps1`, que detecta el dispositivo automáticamente, y consulta `/api/estado` por Wi-Fi solo como **respaldo automático** cuando no llega telemetría USB. El firmware, el protocolo ESP-NOW, los LED y el buzzer no se modifican. Contrato completo en [`docs/serial-ndjson.md`](../docs/serial-ndjson.md).

1. Conecta el receptor al PC por su cable USB. Aparece como un puerto COM (por ejemplo `COM6`, *Silicon Labs CP210x USB to UART Bridge*) y el lector lo detecta solo. La conexión a la Wi-Fi `SismoAlert_Offline` (canal 6) solo es necesaria si quieres tener disponible el respaldo automático y el panel local del ESP32 en `http://192.168.4.1/`.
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
   Arranca en modo `serial` (principal) con respaldo WiFi automático tras 8 s sin datos; puedes forzar el modo antiguo con `--source http`. Mantén esa ventana abierta. **No abras a la vez el Monitor serie de Arduino IDE en el mismo COM:** el puerto es exclusivo. Consulta `http://localhost/DashboardSismoAlert/`, inicia sesión como administrador y abre el panel: la franja superior muestra el estado de conexión del enlace y las tarjetas muestran el estado del receptor, la última telemetría, RSSI e intensidad. Al llegar la primera muestra nueva, el estado y las gráficas mostrarán telemetría REAL y los eventos confirmados se guardarán en MySQL.
6. Si reinicias el PC o quieres iniciar el recolector automáticamente, configura posteriormente una tarea de Windows que ejecute ese mismo comando al iniciar sesión.

### Qué verás en el Dashboard

- **Franja de conexión** con los cinco estados: `SIN DISPOSITIVO`, `CONECTADO`, `RECIBIENDO TELEMETRÍA`, `SIN DATOS`, `ERROR DE COMUNICACIÓN`, más el puerto y la fuente activa (USB o respaldo WiFi).
- **Estado del receptor:** `NORMAL`, `REFERENCIA`, `ALERTA`, `ERROR_SENSOR` o `SIN_ENLACE`.
- **Última telemetría:** fecha y hora de recepción, RSSI en dBm y intensidad de vibración en g.
- **Alerta general (solo administrador):** los botones `ACTIVAR ALERTA GENERAL` y `FINALIZAR ALERTA` guardan un evento real en el historial y hacen que `GET /api/public/status` devuelva `{"estado":"ALERTA"}`.
- **Historial y gráficas:** filtros por tipo/fecha, exportación CSV, gráfica de aceleración e intensidad (umbral 0,12 g) y eventos recientes.

La API pública preparada para futuros integradores es `GET http://localhost/DashboardSismoAlert/api/public/status` y solo devuelve `{"estado":"NORMAL"}` o `{"estado":"ALERTA"}`.

El recolector consulta el endpoint V3 cada 250 ms, pero solo inserta una fila por secuencia nueva. La ingestión de telemetría de alta frecuencia no genera una fila de auditoría por muestra; se conserva auditoría para eventos y acciones administrativas, evitando que la tabla de auditoría crezca cuatro registros por segundo; los reintentos de la misma secuencia son idempotentes. La edad de la última muestra se calcula desde la hora de ingesta del servidor y caduca a los 2,5 s. El campo `receivedAtGatewayUptimeMs` queda en cero porque este firmware no expone el uptime del receptor; `emitterUptimeMs` conserva el reloj monotónico real del emisor. No se inventa una fecha UTC de medición.

El firmware V3 entrega el contador del último evento, no un flujo completo de todos los eventos históricos. Por eso, si el PC/recolector permanece apagado durante varias transiciones, el historial de MySQL puede quedar incompleto; el CSV y anillo local del receptor se conservan como evidencia complementaria. La ingestión no confirma el funcionamiento físico del buzzer: ese comportamiento sigue siendo autónomo en el ESP32.

## Simulación del dashboard

La plantilla `xampp.example.php` deja el modo **Simulación** desactivado por defecto; puedes habilitarlo manualmente solo para pruebas locales. Tras iniciar sesión o abrir el panel, espera a que cargue el estado y selecciona **Simulación** en el menú lateral. Permite probar reposo, anomalía, falla de sensor, pérdida de enlace, calibración, perfil no válido y espera de datos. Son valores sintéticos generados en el navegador: no proceden del MPU6050/ESP32, no activan LEDs ni buzzer, no se envían al backend y no se guardan en MySQL. Para ocultar la opción, cambia `DEMO_ENABLED` a `false` en `xampp.local.php`.

## Uso y límites

- URL local: `http://localhost/DashboardSismoAlert/`.
- Para detenerlo, detén Apache y MySQL desde XAMPP.
- La API solo acepta HTTP cuando el origen y el cliente son localhost/loopback. No publiques este modo en una LAN ni abras el puerto 80 al exterior. Para uso en red, conserva HTTPS y configura certificados válidos.
- La demostración continúa desactivada por defecto. La integración V3 usa el recolector PHP descrito arriba; no se flashea ni altera el firmware.
- Para restablecer la contraseña de un usuario usa el comando CLI existente `backend/bin/admin.php reset-password NOMBRE`, pasando la contraseña por stdin.
- XAMPP distribuye MariaDB en lugar de Oracle MySQL. La migración usa sintaxis compatible con MariaDB 10.11 y MySQL 8.

## Solución de problemas

- **Apache no inicia:** revisa que el puerto 80 no esté ocupado (IIS/World Wide Web Publishing Service suele reservarlo).
- **MySQL no inicia:** revisa que no exista otro servicio MariaDB/MySQL usando el 3306.
- **No conecta a la base:** confirma que importaste `xampp/install.sql`, que el servicio MySQL está activo y que los datos de `xampp.local.php` coinciden.
- **Error Argon2id:** instala una versión actual de XAMPP/PHP que exponga Argon2id; no se rebaja el algoritmo de hash de contraseñas.
- **Error 404 en API:** confirma que `.htaccess` se encuentra en la raíz del proyecto y que Apache permite `AllowOverride All` para `htdocs`.

Documentación oficial: [FAQ de XAMPP para Windows](https://www.apachefriends.org/es/faq_windows.html).
