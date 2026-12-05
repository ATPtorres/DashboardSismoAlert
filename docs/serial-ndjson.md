# Salida serial USB del Receptor SismoAlert Integral V3 (NDJSON)

Este documento define el **contrato estable** de la comunicación principal entre el **Receptor ESP32** y el
**Dashboard Administrador**. Cualquier aplicación conectada al puerto COM puede leerlo.

> El panel local `http://192.168.4.1` y sus endpoints (`/api/estado`, `/api/qos`, `/api/historial`) **no se
> modifican** y siguen siendo el mecanismo de respaldo si la PC o el Dashboard no están disponibles.
> `GET /api/historial` es un anillo de 64 filas sin cursor de recuperación; las escrituras persistentes se
> difieren hasta 30 s. No garantiza recuperar eventos perdidos durante una interrupción del colector.

## 1. Transporte

| Parámetro | Valor |
| --- | --- |
| Interfaz | UART USB del ESP32 (puerto COM) |
| Velocidad | `115200` baudios, 8 datos, sin paridad, 1 bit de parada |
| Codificación | UTF-8 |
| Terminador de línea | `\r\n` (`Serial.println`) |
| Formato | **NDJSON**: un objeto JSON por línea, sin espacios ni saltos internos |

## 2. Cuándo se emite una línea

El receptor emite **exactamente una línea JSON por actualización válida del estado**:

1. Cada paquete `DATO` del emisor con `secuencia` creciente (nominalmente cada 250 ms).
2. Cada paquete `EVENTO` nuevo (número de evento o secuencia nuevo).
3. La transición a `SIN_ENLACE` cuando vence la vigencia de 2500 ms sin datos.

No se emite nada al arrancar hasta que existe una actualización válida; mientras tanto el lector reporta
`SIN DATOS`.

## 3. Líneas que NO son JSON

El puerto también imprime texto plano de diagnóstico. **No son telemetría y deben ignorarse:**

```text
RECEPTOR INTEGRAL V3 LISTO | CCMP | 104 bytes | http://192.168.4.1/?v=3
ESTADO NORMAL
ESTADO ALERTA
ESTADO SIN_ENLACE
{"fase":"FINALIZADA",...}          <- resultado de la prueba QoS, sin "estado"/"secuencia"
```

Regla de filtrado recomendada: leer solo las líneas que empiezan con `{` y terminan con `}`, y que contienen
las claves `estado` **y** `secuencia`. `tools/serial-reader.ps1` ya aplica esa regla.

## 4. Esquema

Una línea real:

```json
{"estado":"NORMAL","evento":3,"cambio":0.045,"secuencia":120,"rssi":-61,"timestamp":123456,"antiguedadMs":12,"origen":"SENSOR","nodo":1,"arranque":4194304,"tiempoEmisorMs":123000,"enlace":true,"sensorOK":true,"referenciaLista":true,"ax":-0.012345,"ay":0.004567,"az":0.998765,"gx":0.12,"gy":-0.34,"gz":0.56,"confirmado":3,"sinAck":false,"latitud":-17.3977900,"longitud":-66.1495400}
```

Otra, en alerta:

```json
{"estado":"ALERTA","evento":4,"cambio":0.680,"secuencia":121,"rssi":-59,"timestamp":123789,"antiguedadMs":8,"origen":"SENSOR","nodo":1,"arranque":4194304,"tiempoEmisorMs":123250,"enlace":true,"sensorOK":true,"referenciaLista":true,"ax":0.154000,"ay":-0.221000,"az":1.043000,"gx":12.4,"gy":-8.1,"gz":3.2,"confirmado":4,"sinAck":false,"latitud":-17.3977900,"longitud":-66.1495400}
```

### Campos obligatorios (contrato mínimo)

| Campo | Tipo | Descripción |
| --- | --- | --- |
| `estado` | string | `REFERENCIA`, `NORMAL`, `ALERTA`, `ERROR_SENSOR`, `SIN_ENLACE`, `INICIANDO` |
| `evento` | entero ≥ 0 | Número del último evento del emisor |
| `cambio` | float ≥ 0 | Magnitud del cambio de aceleración en g |
| `secuencia` | entero ≥ 1 | Secuencia del paquete de telemetría |
| `rssi` | entero ≤ 0 | RSSI del enlace ESP-NOW en dBm |
| `timestamp` | entero ≥ 0 | `millis()` del receptor en el momento de emitir |
| `antiguedadMs` | entero ≥ 0 | Edad de la muestra respecto al reloj del receptor |

### Campos extendidos

| Campo | Tipo | Descripción |
| --- | --- | --- |
| `origen` | string | Siempre `"SENSOR"` (datos reales, no simulados) |
| `nodo` | entero | Identificador del nodo, siempre `1` |
| `arranque` | entero > 0 | Identificador de arranque del emisor; cambia al reiniciar |
| `tiempoEmisorMs` | entero | `millis()` del emisor |
| `enlace` | booleano | `false` cuando la muestra está vencida |
| `sensorOK` | booleano | `false` en `ERROR_SENSOR` o sin enlace |
| `referenciaLista` | booleano | `false` mientras calibra la referencia |
| `ax,ay,az` | float | Aceleración en g (±2 g, `16384 LSB/g`) |
| `gx,gy,gz` | float | Giroscopio en °/s (±250 °/s, `131 LSB/°/s`) |
| `confirmado` | entero ≥ 0 | Último evento confirmado con ACK |
| `sinAck` | booleano | `true` si el último evento sigue sin ACK |
| `latitud,longitud` | float | Coordenadas **configuradas** en firmware, no GPS |

**Compatibilidad:** se añadirán campos; nunca se quitarán ni cambiará el tipo de los existentes dentro de la
versión 3. Un lector debe ignorar los campos desconocidos.

## 5. Ejemplo de lectura

### PowerShell

```powershell
$port = New-Object System.IO.Ports.SerialPort('COM5',115200,'None',8,'One')
$port.Open()
while ($true) {
  $line = $port.ReadLine().Trim()
  if ($line.StartsWith('{')) {
    $t = $line | ConvertFrom-Json
    "{0}  seq={1}  cambio={2} g  rssi={3} dBm" -f $t.estado,$t.secuencia,$t.cambio,$t.rssi
  }
}
$port.Close()
```

### Monitor serie de Arduino IDE

Herramientas → Puerto → seleccionar el COM del ESP32 → Monitor serie a `115200`. Se ven las líneas JSON una
debajo de otra.

### Colector oficial del proyecto

```powershell
C:\xampp\php\php.exe .\tools\esp32-collector.php
```

Lee el NDJSON, lo ingresa en MySQL y muestra el estado de conexión. Ver `docs/test-serial.md`.

## 6. Estados de conexión reportados por el lector

`tools/serial-reader.ps1` publica además líneas de estado con la clave `_collectorStatus`:

| Estado | Significado |
| --- | --- |
| `SIN DISPOSITIVO` | No se detectó ningún puerto serial ESP32 |
| `CONECTADO` | Puerto abierto a la velocidad configurada |
| `RECIBIENDO TELEMETRÍA` | Líneas JSON válidas recibidas |
| `SIN DATOS` | Puerto abierto pero sin telemetría reciente (≥ 3,5 s) |
| `ERROR DE COMUNICACIÓN` | Fallo al abrir o leer el puerto |

Estas líneas **no** son telemetría: el colector las separa y las envía a
`POST /internal/v1/ingest/serial-status`, que las persiste en la tabla `gateway_status` y las publica en
`GET /api/v1/state` como `serialConnection`.
