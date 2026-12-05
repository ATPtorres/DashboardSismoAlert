# Integración: SismoAlert Integral V3 + XAMPP

## Firmware externo inspeccionado

Se inspeccionaron los dos ZIP/RAR suministrados por el usuario. No se copiaron sketches, claves ni credenciales al repositorio.

- Emisor: `SismoAlert_Integral_V3_Emisor.ino`, MPU6050 por I²C (SDA 21/SCL 22), referencia de 40 muestras, detector NORMAL/ALERTA/ERROR_SENSOR y telemetría nominal cada 250 ms.
- Receptor: `SismoAlert_Integral_V3_Receptor.ino`, SoftAP `SismoAlert_Offline`, canal 6, `192.168.4.1`, servidor HTTP local, historial circular y ACK de eventos.
- Protocolo: V3, estructura `Paquete` de 104 bytes; ESP-NOW cifrado, un nodo (ID 1).
- Endpoint consultado por el adaptador: `GET http://192.168.4.1/api/estado`.
- Campos usados: `origen`, `hayDatos`, `estado`, `enlace`, `sensorOK`, `referenciaLista`, `nodo`, `arranque`, `secuencia`, `tiempoEmisorMs`, `antiguedadMs`, `rssi`, `cambio`, `ax/ay/az`, `gx/gy/gz`, `evento`, `confirmado`, `sinAck`, `latitud/longitud`.
- Las coordenadas son configuradas en firmware, no GPS. El adaptador las marca `physicalInstallationVerified=false`.

El usuario confirma que ambos ESP32 ya fueron validados físicamente. El adaptador no cambia sketches, claves ESP-NOW, canal, temporización de alarma, LEDs ni buzzer.

## Arquitectura de integración implementada en esta rama

```text
MPU6050 -> ESP32 emisor --ESP-NOW V3--> ESP32 receptor
                                         | 1) USB serial NDJSON (principal) · tools/serial-reader.ps1
                                         | 2) panel local HTTP (respaldo automático) · GET /api/estado
                                         v
                              PC conectado al SoftAP
                              tools/esp32-collector.php
                                         |
                                         v
                              Apache/PHP XAMPP
                              /internal/v1/ingest/*
                                         |
                                         v
                              MariaDB/MySQL
                                         |
                                         v
                              Dashboard /api/v1/state
```

### Enlace principal USB serial

El receptor emite **un objeto JSON por línea (NDJSON)** en su UART USB a 115200 baudios, con el mismo contenido
del JSON del panel local más `antiguedadMs`. El contrato completo está en [`serial-ndjson.md`](serial-ndjson.md); al
firmware solo se le añadió ese campo y la función de emisión, sin tocar `protocolo_v3.h` ni el emisor.

`tools/serial-reader.ps1` detecta el puerto CP210x/CH340 automáticamente (o el indicado en
`.local/serial-port.json`), ignora las líneas que no son telemetría y publica los cinco estados de conexión
(`SIN DISPOSITIVO`, `CONECTADO`, `RECIBIENDO TELEMETRÍA`, `SIN DATOS`, `ERROR DE COMUNICACIÓN`).

`tools/esp32-collector.php` usa el serial como fuente **principal** y solo consulta `http://192.168.4.1/api/estado`
como **respaldo automático** cuando no llega telemetría USB durante `SERIAL_FALLBACK_MS` (8 s por defecto); vuelve
al serial en cuanto reaparece. Con `--source http` conserva el comportamiento anterior de consulta única. En
cualquier caso la ingesta en MySQL y la API no cambian.

### Estado de conexión y alerta general

- `POST /internal/v1/ingest/serial-status` guarda el estado del enlace en `gateway_status`;
  `GET /api/v1/state` lo publica como `serialConnection` (`status`, `port`, `source`, `detail`, `ageMs`).
- `POST /api/v1/manual-alert` (solo ADMINISTRADOR, con CSRF) activa o finaliza una **alerta general**: escribe un
  evento real tipo `ANOMALIA`/`NORMAL` en `events` y una fila por sector en `manual_alerts`. Las acciones manuales
  piden la contraseña actual; el timeout web de 10 s solo se acepta si el evento REAL y la telemetría siguen vigentes.
  No envía comandos ESP-NOW: el protocolo y el firmware no se alteran.
- `PATCH /api/v1/node-locations` guarda una versión auditada de la ubicación administrativa del nodo. Se muestra
  solo a sesiones con alcance sectorial y `appliedToHardware=false`; no cambia la ubicación persistida por el emisor.
- `GET /api/public/status` devuelve `{"estado":"NORMAL"}` o `{"estado":"ALERTA"}` para futuros integradores.

El proceso PHP CLI consulta el JSON V3 cada 250 ms. Solo envía una fila por secuencia nueva, más el último evento identificado por `arranque:evento`. Las escrituras se realizan con el token aleatorio de gateway y las transacciones existentes; el dashboard no recibe el token. La API proyecta las lecturas más recientes únicamente a usuarios autenticados con acceso al sector. La vista pública sigue sin exponer coordenadas ni diagnóstico.

La edad de la lectura se calcula con `ingested_at` del servidor y el enlace caduca a los 2500 ms. El colector no reingiere la misma secuencia cuando el receptor declara que el último paquete ya está vencido. `receivedAtGatewayUptimeMs` vale cero: V3 no expone uptime del receptor. `emitterUptimeMs` conserva el reloj monotónico real del emisor; no se fabrica UTC de medición.

## Límites conocidos

1. El endpoint V3 expone el contador del último evento, no un cursor completo del historial. `GET /api/historial` devuelve un anillo de 64 filas sin cursor; además, las escrituras NVS se difieren hasta 30 s. No es seguro usarlo como recuperación completa. Si el colector permanece detenido durante varias transiciones, no se garantiza recuperar todos los eventos perdidos. El historial/CSV local del receptor es una fuente complementaria, también limitada.
2. El recolector necesita que el PC esté conectado al SoftAP y que Apache/MySQL estén activos. Si XAMPP o el PC se apagan, la detección y los actuadores ESP32 continúan autónomos; la persistencia se reanuda al volver.
3. La integración no convierte el ACK de MySQL en ACK ESP-NOW ni prueba la actuación del buzzer.
4. Las lecturas de giroscopio, RSSI, cambio, contadores y ubicación quedan preservadas en el payload de telemetría; la vista inicial utiliza aceleración y estado de detección. RMS/peak y ventanas V4 siguen no disponibles.
5. El frontend de este repositorio se sirve desde Apache/XAMPP. El panel local existente del receptor permanece independiente; esta rama no flashea recursos web al ESP32.
6. El acceso XAMPP por HTTP se limita a localhost. El PC consulta el ESP32 por su SoftAP; no se expone el backend PHP a la LAN.

## Aprovisionamiento local

El token se genera con `tools/provision-esp32.ps1`, se guarda como hash en la tabla `gateways` y se copia manualmente en `backend/config/xampp.local.php`. Nunca se añade al repositorio. Gateway predeterminado: `esp32-receptor-v3`; nodo: `1`; sector inicial: `S01`; origen: `REAL`.

La plantilla XAMPP deja `DEMO_ENABLED=false`. Una configuración local preexistente debe actualizarse explícitamente; el modo de simulación nunca debe confundirse con la telemetría real.
