# Pruebas del enlace serial USB · SismoAlert V3

Guía completa de verificación tras la migración a **USB serial como enlace principal** con **WiFi como respaldo
automático**. Todo se prueba en local, sin Internet y sin servicios externos.

> El monitor experimental no predice terremotos ni sustituye las alertas oficiales.

## 0. Requisitos previos

1. XAMPP con **Apache** y **MySQL** activos.
2. Esquema al día:
   - Instalación nueva: importar `xampp/install.sql` (ya incluye las tablas 001–003).
   - Instalación existente: importar `backend/migrations/003.sql` (idempotente; crea `gateway_status` y `manual_alerts`).
   - Comprobación en phpMyAdmin: deben existir `gateway_status` y `manual_alerts`, y la versión `3` en `schema_migrations`.
3. `backend/config/xampp.local.php` copiado de `xampp.example.php` con:
   - `DEVICE_TOKEN` de64 caracteres hexadecimales (lo genera `.\tools\provision-esp32.ps1`).
   - `COLLECTOR_SOURCE => 'serial'`, `SERIAL_PORT => 'AUTO'`, `SERIAL_BAUD => 115200`, `SERIAL_FALLBACK_MS => 8000`.
4. Receptor SismoAlert Integral V3 conectado al PC por USB (aparece como `COMx`, p. ej. `COM6` *Silicon Labs CP210x*).
5. Emisor alimentado y asociado (para las pruebas de telemetría y alerta).
6. Cuenta **ADMINISTRADOR** creada con `backend/bin/admin.php bootstrap`.

> **Importante:** el puerto COM es exclusivo. No abras el Monitor serie de Arduino IDE ni otro lector mientras
> corre `tools/esp32-collector.php`.

---

## Criterios de aceptación (11)

| # | Criterio | Sección |
| --- | --- | --- |
| 1 | El receptor emite NDJSON válido por USB sin tocar `protocolo_v3.h` ni el emisor | 1 |
| 2 | El lector detecta el puerto automáticamente y se recupera al reconectar | 2 |
| 3 | El Dashboard muestra los 5 estados de conexión | 3 |
| 4 | El serial es la fuente principal y WiFi entra como respaldo automático | 4 |
| 5 | El panel muestra estado, alerta, última telemetría, RSSI, intensidad, fecha/hora y conexión | 5 |
| 6 | Se distinguen `NORMAL`, `REFERENCIA`, `ALERTA`, `ERROR_SENSOR` y `SIN_ENLACE` | 6 |
| 7 | El historial guarda cambios, permite filtrar y exportar CSV | 7 |
| 8 | Las gráficas muestran vibración, intensidad y eventos recientes | 8 |
| 9 | `ACTIVAR ALERTA GENERAL` / `FINALIZAR ALERTA` se comportan como una alerta real | 9 |
| 10 | `GET /api/public/status` responde `NORMAL` o `ALERTA` | 10 |
| 11 | Todo funciona offline y lo nuevo es exclusivo del administrador | 11 |

---

## 1. Salida NDJSON del receptor (criterio 1)

**Objetivo:** verificar que el USB emite un objeto JSON por línea con el contenido del contrato.

1. Abre el Monitor serie de Arduino IDE (`Herramientas → Puerto → COMx`, `115200`).
2. Reinicia el receptor (botón EN/RESET). Debes ver primero:
   ```text
   RECEPTOR INTEGRAL V3 LISTO | CCMP | 104 bytes | http://192.168.4.1/?v=3
   ```
3. Con el emisor encendido, aparecen líneas como:
   ```json
   {"estado":"NORMAL","evento":0,"cambio":0.045,"secuencia":120,"rssi":-61,"timestamp":123456,"antiguedadMs":12,"origen":"SENSOR","nodo":1,"arranque":4194304,"tiempoEmisorMs":123000,"enlace":true,"sensorOK":true,"referenciaLista":true,"ax":-0.012,"ay":0.004,"az":0.998,"gx":0.12,"gy":-0.34,"gz":0.56,"confirmado":0,"sinAck":false,"latitud":-17.39779,"longitud":-66.14954}
   ```
4. Cierra el Monitor serie.

**Resultado esperado:** una línea JSON por actualización válida; `secuencia` creciente; `antiguedadMs` presente.
Las líneas de texto (`ESTADO NORMAL`, QoS) **no** son telemetría y deben ignorarse.

Verificación alternativa sin IDE (PowerShell):

```powershell
$p = New-Object System.IO.Ports.SerialPort('COM6',115200,'None',8,'One'); $p.Open()
try { while ($true) { $l = $p.ReadLine(); if ($l.StartsWith('{')) { ($l | ConvertFrom-Json).estado } } } finally { $p.Close() }
```

## 2. Auto-detección del puerto (criterio 2)

1. Detén cualquier lector en uso.
2. Ejecuta en PowerShell, desde la raíz del repositorio:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\serial-reader.ps1 -Port AUTO
   ```
3. **Sin desconectar nada**, debe aparecer en ≤5 s:
   ```json
   {"port":"COM6","_collectorStatus":"CONECTADO","detail":"Puerto COM6 abierto a 115200 bps"}
   ```
4. **Arranque en frío (orden inverso):** detén el lector, desconecta el ESP32 (deja solo `COM1` u otros puertos que no sean USB-serial) y vuelve a ejecutarlo en `AUTO`. Debe reportar `SIN DISPOSITIVO` y **no abrir `COM1`**. Enchufa el receptor: en ≤5 s debe aparecer `CONECTADO` con el nuevo `COMx`.
5. Desconecta el USB del receptor: el lector debe reportar `SIN DISPOSITIVO` y reintentar.
6. Vuelve a conectarlo: debe volver a `CONECTADO`/`RECIBIENDO TELEMETRÍA` sin reiniciar nada.
7. **Cambio de puerto físico:** con el lector abierto, mueve el receptor a otro puerto USB. Windows le asigna otro `COMx`; en ≤5 s el lector debe cerrar el anterior y reportar el nuevo puerto.
8. Detén con `Ctrl+C`.

**Selección manual (opcional):** si el adaptador no se identifica por PnP, fija `'SERIAL_PORT' => 'COMx'` o crea `.local/serial-port.json` con `{"port":"COM5"}`. Tiene prioridad sobre `-Port`/`SERIAL_PORT`; `{"port":"AUTO"}` o archivo ausente restauran la detección automática.

## 3. Los 5 estados en el Dashboard (criterio 3)

1. Abre `http://localhost/DashboardSismoAlert/` e inicia sesión como **administrador**.
2. En la franja superior debe verse el estado del enlace (`SIN DISPOSITIVO`, `CONECTADO`, `RECIBIENDO TELEMETRÍA`,
   `SIN DATOS`, `ERROR DE COMUNICACIÓN`) con el puerto y la fuente (`USB serial` o `WiFi respaldo`).
3. Inicia el colector:
   ```powershell
   C:\xampp\php\php.exe .\tools\esp32-collector.php
   ```
4. Observa las transiciones:

| Acción | Estado esperado |
| --- | --- |
| Colector corriendo, receptor desconectado | `SIN DISPOSITIVO` |
| Receptor conectado, sin emisor / sin telemetría | `CONECTADO` o `SIN DATOS` |
| Emisor encendido y enlace ESP-NOW activo | `RECIBIENDO TELEMETRÍA` |
| Receptor con puerto abierto pero sin emisor > 3,5 s | `SIN DATOS` |
| Lector con fallo de puerto | `ERROR DE COMUNICACIÓN` |

5. Comprueba en phpMyAdmin que la tabla `gateway_status` se actualiza (una fila, columnas `status`, `port`,
   `source`, `detail`, `updated_at`).

## 4. Serial principal + respaldo WiFi (criterio 4)

1. Con el colector corriendo y telemetría USB activa, la consola muestra `Estado: RECIBIENDO TELEMETRÍA · SERIAL`
   y la tarjeta de conexión indica `USB serial`.
2. Desconecta el cable USB del receptor. Tras `SERIAL_FALLBACK_MS` (8 s) el colector pasa a consultar
   `http://192.168.4.1/api/estado`; si el PC está en la Wi-Fi `SismoAlert_Offline`, la consola imprime
   `Telemetría WiFi de respaldo activa` y el Dashboard muestra `WiFi respaldo`.
3. Si el PC **no** está en esa Wi-Fi, el estado será `ERROR DE COMUNICACIÓN` (no hay respaldo disponible) y el
   Dashboard lo refleja; el historial y la API siguen respondiendo.
4. Vuelve a conectar el USB: en cuanto llegue una línea NDJSON nueva, el colector vuelve a `SERIAL` solo.
5. Modo antiguo (respaldo forzado), opcional:
   ```powershell
   C:\xampp\php\php.exe .\tools\esp32-collector.php --source http
   ```

**Resultado esperado:** nunca se pierde la ingesta; la fuente USB siempre tiene prioridad y la conmutación es
automática en ambos sentidos.

## 5. Contenido del panel (criterio 5)

Con telemetría real en curso, verifica en la vista general:

| Elemento | Esperado |
| --- | --- |
| Estado del receptor | `NORMAL` / `REFERENCIA` / `ALERTA` / `ERROR_SENSOR` / `SIN_ENLACE` |
| Nivel de alerta | Tarjeta/banner `ALERTA` cuando corresponde, `NORMAL` en reposo |
| Última telemetría | Fecha y hora de recepción (`dd/mm/aa hh:mm:ss`, hora Bolivia) |
| RSSI | Valor en dBm (p. ej. `-61`) |
| Intensidad de vibración | Valor en g con 3 decimales y `0,12 g` como umbral |
| Estado de conexión | Franja de conexión con puerto y fuente |
| Antigüedad | Segundos desde la última recepción y vencimiento de 2,5 s |

Pulsa **Pausar** y verifica que las gráficas se congelan y que el estado sigue siendo legible.

## 6. Estados del receptor (criterio 6)

| Prueba física | Estado esperado en el panel |
| --- | --- |
| Reposo, referencia estable | `NORMAL` |
| Al arrancar, antes de calibrar | `REFERENCIA` |
| Golpe/movimiento ≥ 0,12 g durante 2 muestras | `ALERTA` (banner rojo + buzzer físico) |
| MPA6050 sin responder / desconectado en el emisor | `ERROR_SENSOR` |
| Apagar el emisor > 2,5 s | `SIN_ENLACE` |
| Restaurar el emisor | vuelve a `NORMAL` con nuevo `arranque` si se reinició |

## 7. Historial, filtros y CSV (criterio 7)

1. Genera al menos: una alerta, su recuperación, una pérdida de enlace y un reinicio del emisor.
2. Abre **Historial** y verifica que aparecen los eventos (`ANOMALIA`, `NORMAL`, `SIN_ENLACE`, `REINICIO`...).
3. Filtra por tipo y por rango de fechas: el resultado debe acotarse.
4. Exporta CSV (`Exportar CSV`) y ábrelo: debe conservar columnas, negativos y sin fórmulas activas.
5. Verifica la alerta manual (sección 9) también aparece con origen `REAL`.
6. Reinicia el colector y el Dashboard: los eventos persisten en MySQL.

## 8. Gráficas (criterio 8)

1. **Vibración:** curva de aceleración de los últimos 60 s con eje X/Y/Z y leyenda.
2. **Intensidad:** segunda curva con el umbral `0,12 g` marcado; los valores provienen de `cambio` del firmware.
3. **Eventos recientes:** lista con hora, tipo y nodo; los incidentes rompen la línea de la gráfica (hueco visible).
4. Al pausar, ambas gráficas se detienen; al reanudar, siguen desde el nuevo estado.

## 9. Alerta general manual (criterio 9)

1. Inicia sesión como **ADMINISTRADOR**. Aparece la barra `ALERTA GENERAL`.
2. Pulsa **ACTIVAR ALERTA GENERAL**:
   - La tarjeta de estado muestra `ALERTA GENERAL` y el banner rojo permanece visible.
   - Aparece un evento `ANOMALIA` de origen `REAL` en el historial (id `MANUAL:S01:...`).
   - `GET /api/public/status` pasa a `{"estado":"ALERTA"}`.
   - En `phpMyAdmin`, `manual_alerts.active = 1`.
3. Pulsa **FINALIZAR ALERTA**:
   - El estado vuelve al valor del receptor.
   - Se registra un evento `NORMAL` de origen `REAL`.
   - `GET /api/public/status` vuelve a `{"estado":"NORMAL"}`.
4. Repite el mismo botón dos veces: no debe duplicar eventos (respuesta `unchanged:true`).
5. Con una cuenta **USUARIO**: la barra no se muestra y `POST /api/v1/manual-alert` responde `403`.
6. Sin sesión (o sin cabecera `X-CSRF-Token`): la API responde `401`/`403`.

> La alerta manual **no** envía comandos al ESP-NOW: el protocolo, el emisor, los LED y el buzzer no cambian.

## 10. API pública preparada (criterio 10)

```powershell
Invoke-RestMethod http://localhost/DashboardSismoAlert/api/public/status
```

| Situación | Respuesta |
| --- | --- |
| Sin alerta vigente | `{"estado":"NORMAL"}` |
| Alerta del receptor vigente o alerta manual activa | `{"estado":"ALERTA"}` |
| Reinicio del colector / sin datos recientes | `{"estado":"NORMAL"}` (no se inventa una alerta) |

No requiere sesión, no expone sectores, coordenadas ni nodos, y no depende de Internet.

## 11. Offline y roles (criterio 11)

1. Desconecta el PC de Internet (solo red local o ninguna). Dashboard, API, MySQL, historial y CSV siguen funcionando.
2. Verifica que no hay llamadas a dominios externos en `F12 → Network` (todo es mismo origen).
3. Comprueba los permisos:

| Acción | USUARIO | ADMINISTRADOR |
| --- | --- | --- |
| Ver telemetría, gráficas e historial | ✔ | ✔ |
| Ver la franja de conexión serial | ✔ | ✔ |
| Activar/finalizar alerta general | ✘ (403, botones ocultos) | ✔ |
| Ver `manualAlert` completo (sector) | parcial (sector oculto) | ✔ |
| Gestionar cuentas | ✘ | ✔ |

4. `GET /api/v1/commands` sigue respondiendo `501 CAPABILITY_UNAVAILABLE` (regresión preservada).

---

## Solución de problemas

- **`Configure DEVICE_TOKEN en backend/config/xampp.local.php` (código 2):** falta o no es un token hex de 64
  caracteres. Ejecuta `.\tools\provision-esp32.ps1` y pega el valor.
- **`gateway_status AUSENTE`:** importa `backend/migrations/003.sql` en phpMyAdmin.
- **`SIN DISPOSITIVO` con el USB conectado:** otro proceso usa el COM (Monitor serie, otra consola). Ciérralo.
- **El receptor se reinicia cada vez que arranca el colector:** el lector abre el puerto y activa DTR/RTS; es
  normal en ESP32. Si molesta, usa el cable/ajuste de flujo o conecta el receptor a un hub con DTR ignorado.
- **`ERROR DE COMUNICACIÓN` con serial y WiFi apagado:** es el comportamiento esperado cuando no hay ni USB ni
  respaldo; reconecta el USB.
- **El Dashboard no cambia:** verifica `SERIAL_FALLBACK_MS` y recarga con `Ctrl+F5`; el estado caduca a los 15 s
  sin reporte del colector.
- **Puerto equivocado:** crea `.local/serial-port.json` con `{"port":"COM5"}`.
- **El colector corre pero el Dashboard no avanza:** revisa `.local/collector.log` (log del colector) y
  `.local/collector.err.log`. El lector entrega sus líneas NDJSON por el archivo
  `.local/serial-stream.ndjson` (no por pipe: en Windows `fread()` sobre el pipe de `proc_open()` se
  bloquea); si ese archivo no crece, el problema está en `serial-reader.ps1` o en el COM.
- **`HTTP 409 ... /ingest/events` en el log:** el evento ya existía en MySQL con la primera versión
  escrita (al reiniciar el colector el payload trae otro `receivedAtGatewayUptimeMs`). El colector lo
  acepta y conserva el registro original; no es un fallo.

## Regresiones que no deben romperse

```powershell
npm test                # 18 pruebas de dominio
npm run build           # estáticos y gzip dentro del presupuesto
C:\xampp\php\php.exe -l tools\esp32-collector.php
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\serial-reader.ps1 -Port AUTO   # Ctrl+C al terminar
```

Con Docker disponible además: `npm run test:integration` (verifica que `/api/v1/commands` sigue en `501`).
