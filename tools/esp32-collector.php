<?php
declare(strict_types=1);

require __DIR__.'/../backend/src/core.php';

if (PHP_SAPI !== 'cli') { http_response_code(404); exit(1); }

// Cualquier intento de conexión (respaldo WiFi 192.168.4.1) queda acotado a 2 s.
// Sin esto, un host inalcanzable puede congelar el bucle hasta default_socket_timeout (60 s).
ini_set('default_socket_timeout', '2');

// Log sin búfer: cada línea llega a la consola o al archivo de inmediato, sin esperar
// a que el buffer de 8 KB se llene (clave para diagnóstico con Start-Process > archivo).
function logLine(string $message): void {
    fwrite(STDOUT, '['.date('H:i:s').'] '.$message."\n");
    fflush(STDOUT);
}

// Tiempo monotónico en segundos: inmune a ajustes del reloj del sistema.
function monoNow(): float {
    return hrtime(true) / 1e9;
}

$cliOpts = getopt('', ['source:', 'port:', 'baud:']);
$source = strtolower((string)($cliOpts['source'] ?? appSetting('COLLECTOR_SOURCE', 'serial')));
if (!in_array($source, ['serial', 'http'], true)) $source = 'serial';

$serialPort = strtoupper((string)($cliOpts['port'] ?? appSetting('SERIAL_PORT', 'AUTO')));
$serialBaud = max(9600, min(921600, (int)($cliOpts['baud'] ?? appSetting('SERIAL_BAUD', 115200))));
$stateUrl = (string)appSetting('ESP32_STATE_URL', 'http://192.168.4.1/api/estado');
$ingestBase = rtrim((string)appSetting('COLLECTOR_INGEST_URL', 'http://localhost/DashboardSismoAlert/internal/v1'), '/');
// Host público que espera el backend; solo se envía si la ingesta va por loopback.
$ingestHost = null;
$originHost = parse_url((string)appSetting('APP_ORIGIN', ''), PHP_URL_HOST);
$ingestUrlHost = parse_url($ingestBase, PHP_URL_HOST);
if (is_string($originHost) && $originHost !== '' && is_string($ingestUrlHost)
    && in_array(strtolower($ingestUrlHost), ['localhost', '127.0.0.1', '::1'], true)) {
    $ingestHost = $originHost;
}
$token = (string)appSetting('DEVICE_TOKEN', '');
$gatewayId = (string)appSetting('DEVICE_GATEWAY_ID', 'esp32-receptor-v3');
$nodeId = (string)appSetting('DEVICE_NODE_ID', '1');
$periodMs = max(100, min(2000, (int)appSetting('COLLECTOR_INTERVAL_MS', 250)));
// Sin telemetría serial durante este lapso se consulta el respaldo WiFi 192.168.4.1.
$serialFallbackMs = max(3000, min(60000, (int)appSetting('SERIAL_FALLBACK_MS', 8000)));

if (!preg_match('/^[a-f0-9]{64}$/D', $token)) {
    fwrite(STDERR, "Configure DEVICE_TOKEN en backend/config/xampp.local.php.\n");
    exit(2);
}
if (!filter_var($ingestBase, FILTER_VALIDATE_URL)) {
    fwrite(STDERR, "COLLECTOR_INGEST_URL no es una URL válida.\n");
    exit(2);
}
if ($source === 'http' && !filter_var($stateUrl, FILTER_VALIDATE_URL)) {
    fwrite(STDERR, "ESP32_STATE_URL no es una URL válida.\n");
    exit(2);
}

function httpJson(string $url, ?array $payload, string $token = '', float $timeout = 2.0, ?string $hostHeader = null): array {
    $headers = ['Accept: application/json'];
    $options = ['method' => $payload === null ? 'GET' : 'POST', 'timeout' => $timeout, 'ignore_errors' => true];
    if ($payload !== null) {
        $headers[] = 'Content-Type: application/json';
        $options['content'] = json_encode($payload, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES);
    }
    if ($token !== '') $headers[] = 'Authorization: Bearer '.$token;
    // El backend exige el host público exacto. Cuando la ingesta va por localhost
    // (mucho más rápida que ngrok) se conserva ese Host para pasar la validación.
    if ($hostHeader !== null && $hostHeader !== '') $headers[] = 'Host: '.$hostHeader;
    $options['header'] = implode("\r\n", $headers);
    $context = stream_context_create(['http' => $options]);
    $raw = @file_get_contents($url, false, $context);
    $status = 0;
    foreach (($http_response_header ?? []) as $header) {
        if (preg_match('/^HTTP\/\S+\s+(\d{3})/', $header, $m)) $status = (int)$m[1];
    }
    if ($raw === false || $status < 200 || $status >= 300) {
        throw new RuntimeException('HTTP '.$status.' en '.parse_url($url, PHP_URL_PATH));
    }
    $decoded = json_decode($raw, true, 32, JSON_THROW_ON_ERROR);
    if (!is_array($decoded)) throw new RuntimeException('Respuesta JSON no válida.');
    return $decoded;
}

function numberValue(array $state, string $key, float $min, float $max): ?float {
    $v = $state[$key] ?? null;
    if (!is_int($v) && !is_float($v)) return null;
    $v = (float)$v;
    return is_finite($v) && $v >= $min && $v <= $max ? $v : null;
}

function locationSnapshot(array $state): ?array {
    $lat = numberValue($state, 'latitud', -90, 90);
    $lon = numberValue($state, 'longitud', -180, 180);
    if ($lat === null || $lon === null) return null;
    // radioReferenciaM llega en la telemetría (NDJSON del receptor y /api/estado).
    $radius = $state['radioReferenciaM'] ?? null;
    $radius = is_numeric($radius) && is_finite((float)$radius) && (float)$radius > 0 && (float)$radius <= 1000000 ? (float)$radius : null;
    return ['latitude'=>$lat, 'longitude'=>$lon, 'radiusM'=>$radius, 'source'=>'FIRMWARE_CONFIG', 'physicalInstallationVerified'=>false];
}

function eventType(string $state): ?string {
    return match ($state) {
        'ALERTA' => 'ANOMALIA',
        'NORMAL' => 'NORMAL',
        'ERROR_SENSOR' => 'ERROR_SENSOR',
        'REFERENCIA' => 'CALIBRANDO',
        'SIN_ENLACE' => 'SIN_ENLACE',
        default => null,
    };
}

function postBatch(string $base, string $path, string $token, array $item, bool $conflictOk = false): void {
    global $ingestHost;
    try {
        $ack = httpJson($base.$path, ['schemaVersion'=>1, 'items'=>[$item]], $token, 2.0, $ingestHost);
    } catch (RuntimeException $e) {
        // 409 IDENTITY_CONFLICT: el backend ya tiene ese evento/serie con la primera versión
        // escrita (el payload lleva receivedAtGatewayUptimeMs, que cambia en cada reinicio).
        // Es el resultado esperado, no un fallo: sin esto la excepción abortaba el lote,
        // la telemetría no se marcaba fresca y el Dashboard caía a ERROR DE COMUNICACIÓN.
        if ($conflictOk && str_contains($e->getMessage(), 'HTTP 409')) {
            static $logged = false;
            if (!$logged) { logLine('Evento ya registrado en MySQL (contenido previo); se conserva el primero.'); $logged = true; }
            return;
        }
        throw $e;
    }
    if (($ack['committed'] ?? false) !== true || ($ack['ackType'] ?? '') !== 'MYSQL_COMMIT') {
        throw new RuntimeException('El backend no confirmó COMMIT en MySQL.');
    }
}

// Cola de telemetría: agrupa varias muestras en un solo POST. El enlace por ngrok
// tarda ~150-300 ms por solicitud; enviar una muestra por vez no alcanzaba los 4 Hz
// del receptor y la cola crecía sin límite (gráfica y avisos con retraso).
$pendingSummaries = [];
$pendingSince = 0.0;
const SUMMARY_BATCH_MAX = 20;
const SUMMARY_FLUSH_SECONDS = 0.5;

function queueSummary(array $summary): void {
    global $pendingSummaries, $pendingSince;
    if (!$pendingSummaries) $pendingSince = monoNow();
    $pendingSummaries[] = $summary;
}

function flushSummaries(string $base, string $token, bool $force = false): void {
    global $pendingSummaries, $pendingSince, $ingestHost;
    if (!$pendingSummaries) return;
    if (!$force && count($pendingSummaries) < SUMMARY_BATCH_MAX && (monoNow() - $pendingSince) < SUMMARY_FLUSH_SECONDS) return;
    while ($pendingSummaries) {
        $batch = array_splice($pendingSummaries, 0, SUMMARY_BATCH_MAX);
        try {
            $ack = httpJson($base.'/ingest/summaries', ['schemaVersion'=>1, 'items'=>$batch], $token, 4.0, $ingestHost);
            if (($ack['committed'] ?? false) !== true || ($ack['ackType'] ?? '') !== 'MYSQL_COMMIT') {
                throw new RuntimeException('El backend no confirmó COMMIT en MySQL.');
            }
        } catch (Throwable $e) {
            // Se descarta el lote fallido para no bloquear la telemetría en vivo;
            // las muestras siguientes siguen llegando.
            $warn = error_get_last();
            $extra = is_array($warn) && isset($warn['message']) ? ' | '.$warn['message'] : '';
            fwrite(STDERR, '['.date('H:i:s').'] Lote de telemetría no confirmado ('.count($batch).' muestras): '.$e->getMessage().$extra."\n");
            break;
        }
    }
    $pendingSince = monoNow();
}

function reportSerialStatus(string $base, string $token, string $status, ?string $port, string $mode, string $detail = ''): void {
    global $ingestHost;
    static $lastSent = '';
    static $lastAt = 0.0;
    static $lastFailAt = 0.0;
    $key = $status.'|'.($port ?? '').'|'.$mode;
    // Reloj monotónico: un ajuste del reloj del sistema (NTP) no debe congelar
    // los reportes de estado ni los reintentos.
    $now = monoNow();
    if ($key === $lastSent && ($now - $lastAt) < 5.0) return;
    try {
        httpJson($base.'/ingest/serial-status', [
            'status' => $status,
            'port' => $port,
            'source' => $mode,
            'detail' => $detail,
        ], $token, 1.5, $ingestHost);
        if ($lastSent === '') logLine('Reporte de conexión aceptado por el backend (MySQL).');
        $lastSent = $key;
        $lastAt = $now;
    } catch (Throwable $e) {
        // Antes este fallo era silencioso y el Dashboard quedaba en SIN DISPOSITIVO sin explicación.
        if ($now - $lastFailAt > 10.0) {
            logLine('Aviso: no se pudo reportar el estado "'.$status.'": '.$e->getMessage());
            $lastFailAt = $now;
        }
    }
}

// Ruta del archivo JSON de configuración manual del puerto ({"port":"COM5"} o {"port":"AUTO"}).
// Si el archivo no existe se usa SERIAL_PORT / --port. Ver tools/serial-reader.ps1.
function serialRuntimeConfigPath(): string {
    $dir = dirname(__DIR__).'/.local';
    if (!is_dir($dir)) @mkdir($dir, 0775, true);
    return $dir.'/serial-port.json';
}

function processStatePayload(array $s, string $ingestBase, string $token, string $nodeId, ?string &$lastSequenceKey, ?string &$lastEventKey, ?string &$lastLinkState): void {
    $estado = (string)($s['estado'] ?? '');
    if ($estado === '' || !isset($s['secuencia']) || !is_int($s['secuencia'])) {
        throw new RuntimeException('El JSON no coincide con SismoAlert Integral V3.');
    }
    $bootVal = isset($s['arranque']) && is_int($s['arranque']) && $s['arranque'] > 0 ? $s['arranque'] : 1;
    $boot = (string)$bootVal;
    $sequence = $s['secuencia'];
    if ($sequence <= 0) return;

    $sequenceKey = $boot.':'.$sequence;
    $axes = [
        'x'=>numberValue($s, 'ax', -16, 16),
        'y'=>numberValue($s, 'ay', -16, 16),
        'z'=>numberValue($s, 'az', -16, 16),
    ];
    $link = array_key_exists('enlace', $s) ? ($s['enlace'] === true) : ($estado !== 'SIN_ENLACE');
    $sampleAgeMs = max(0, (int)($s['antiguedadMs'] ?? 0));
    $sensorOk = array_key_exists('sensorOK', $s) ? ($s['sensorOK'] === true) : ($estado !== 'ERROR_SENSOR' && $estado !== 'SIN_ENLACE');
    $validAxes = $axes['x'] !== null && $axes['y'] !== null && $axes['z'] !== null;
    $valid = $link && $sensorOk && $validAxes;
    $loc = locationSnapshot($s);

    if ($sequenceKey !== $lastSequenceKey && $sampleAgeMs <= 2500) {
        $summary = [
            'nodeId'=>$nodeId,
            'nodeBootId'=>$boot,
            'sequence'=>$sequence,
            'origin'=>'REAL',
            'drill'=>false,
            'receivedAtGatewayUptimeMs'=>max(0, (int)($s['timestamp'] ?? 0)),
            'emitterUptimeMs'=>max(0, (int)($s['tiempoEmisorMs'] ?? ($s['timestamp'] ?? 0))),
            'ageAtObservationMs'=>0,
            'valid'=>$valid,
            'accelerationG'=>$valid ? $axes : null,
            'detectionState'=>$estado,
            'link'=>$link,
            'sensorOK'=>$sensorOk,
            'referenceReady'=>array_key_exists('referenciaLista', $s) ? ($s['referenciaLista'] === true) : ($estado === 'NORMAL' || $estado === 'ALERTA'),
            'changeG'=>numberValue($s, 'cambio', 0, 8) ?? 0.0,
            'gyroscopeDps'=>[
                'x'=>numberValue($s, 'gx', -251, 251),
                'y'=>numberValue($s, 'gy', -251, 251),
                'z'=>numberValue($s, 'gz', -251, 251),
            ],
            'rssiDbm'=>is_int($s['rssi'] ?? null) ? max(-127, min(0, $s['rssi'])) : null,
            'eventNumber'=>max(0, (int)($s['evento'] ?? 0)),
            'confirmedEventNumber'=>max(0, (int)($s['confirmado'] ?? 0)),
            'noAck'=>(($s['sinAck'] ?? false) === true),
            'locationSnapshot'=>$loc,
        ];
        queueSummary($summary);
        $lastSequenceKey = $sequenceKey;
    }

    $eventNumber = max(0, (int)($s['evento'] ?? 0));
    $eventKey = $boot.':'.$eventNumber;
    $type = eventType($estado);
    if ($eventNumber > 0 && $type !== null && ($eventKey !== $lastEventKey || ($estado === 'SIN_ENLACE' && $lastLinkState !== 'SIN_ENLACE'))) {
        $eventId = $estado === 'SIN_ENLACE' ? $eventKey.':linklost:'.$sequence : $eventKey;
        $event = [
            'id'=>$eventId,
            'nodeId'=>$nodeId,
            'nodeBootId'=>$boot,
            'sequence'=>$eventNumber,
            'type'=>$type,
            'origin'=>'REAL',
            'drill'=>false,
            'receivedAtGatewayUptimeMs'=>max(0, (int)($s['timestamp'] ?? 0)),
            'freshness'=>'CURRENT',
            'locationSnapshot'=>$loc,
            'profileId'=>null,
            'timeSource'=>'UNSYNCED',
            'utc'=>null,
        ];
        postBatch($ingestBase, '/ingest/events', $token, $event, true);
        if ($estado !== 'SIN_ENLACE') $lastEventKey = $eventKey;
    }
    $lastLinkState = $estado;
}

// Estado compartido del proceso: la ingesta puede provenir del USB o del respaldo WiFi.
$lastSequenceKey = null;
$lastEventKey = null;
$lastLinkState = null;
$lastError = '';

// Una consulta al respaldo WiFi. Devuelve RECIBIENDO TELEMETRÍA, SIN DATOS o ERROR DE COMUNICACIÓN.
function httpCycle(): string {
    global $stateUrl, $ingestBase, $token, $nodeId, $lastSequenceKey, $lastEventKey, $lastLinkState, $lastError;
    try {
        $s = httpJson($stateUrl, null, '', 1.5);
        if (($s['origen'] ?? null) !== 'SENSOR' || !is_int($s['arranque'] ?? null) || !is_int($s['secuencia'] ?? null)) {
            throw new RuntimeException('El JSON no coincide con SismoAlert Integral V3.');
        }
        if (($s['hayDatos'] ?? false) === true && $s['arranque'] > 0 && $s['secuencia'] > 0) {
            processStatePayload($s, $ingestBase, $token, $nodeId, $lastSequenceKey, $lastEventKey, $lastLinkState);
            flushSummaries($ingestBase, $token, true);
            if ($lastError !== '') { logLine('Telemetría WiFi de respaldo activa.'); $lastError = ''; }
            return 'RECIBIENDO TELEMETRÍA';
        }
        return 'SIN DATOS';
    } catch (Throwable $e) {
        $message = $e->getMessage();
        if ($message !== $lastError) { fwrite(STDERR, '['.date('H:i:s').'] '.$message."\n"); $lastError = $message; }
        return 'ERROR DE COMUNICACIÓN';
    }
}

echo "SismoAlert ESP32 V3 collector activo.\n";
echo "Destino: {$ingestBase} · Gateway: {$gatewayId} · nodo: {$nodeId} · origen: REAL\n";
echo "Ctrl+C para detener. La alarma física del ESP32 no depende de este proceso.\n";
fflush(STDOUT);

if ($source === 'serial') {
    $readerScript = __DIR__.'/serial-reader.ps1';
    if (!is_file($readerScript)) {
        fwrite(STDERR, "No se encontró tools/serial-reader.ps1.\n");
        exit(2);
    }
    $cfgFile = serialRuntimeConfigPath();
    // Canal de datos lector -> colector: un archivo, NO un pipe.
    // En Windows el pipe de proc_open() no admite lectura no bloqueante en PHP
    // (stream_set_blocking() falla y stream_select() reporta "legible" sin datos),
    // por lo que fread() se bloqueaba hasta 30 s y el colector no reportaba nada.
    // Leer el final de un archivo jamás bloquea.
    $streamFile = dirname(__DIR__).'/.local/serial-stream.ndjson';
    $readerOutLog = dirname(__DIR__).'/.local/serial-reader.out.log';
    $readerErrLog = dirname(__DIR__).'/.local/serial-reader.err.log';
    if (!is_dir(dirname($streamFile))) @mkdir(dirname($streamFile), 0775, true);
    $cmd = sprintf(
        'powershell -NoProfile -ExecutionPolicy Bypass -File %s -Port %s -Baud %d -ConfigFile %s -OutFile %s',
        escapeshellarg($readerScript),
        escapeshellarg($serialPort),
        $serialBaud,
        escapeshellarg($cfgFile),
        escapeshellarg($streamFile)
    );
    $currentPort = $serialPort === 'AUTO' ? null : $serialPort;
    echo "Modo principal: SERIAL USB · respaldo WiFi automático tras {$serialFallbackMs} ms sin telemetría.\n";
    echo "Puerto: {$serialPort} · baudios: {$serialBaud} · archivo manual: {$cfgFile}\n";
    echo "Canal lector: {$streamFile}\n";
    fflush(STDOUT);

    while (true) {
        // Cada arranque parte de un stream limpio para no reprocesar líneas viejas.
        @unlink($streamFile);
        clearstatcache(true, $streamFile);
        $proc = proc_open($cmd, [
            0 => ['pipe', 'r'],
            1 => ['file', $readerOutLog, 'ab'],
            2 => ['file', $readerErrLog, 'ab'],
        ], $pipes);
        if (!is_resource($proc)) {
            reportSerialStatus($ingestBase, $token, 'ERROR DE COMUNICACIÓN', $currentPort, 'SERIAL', 'No se pudo iniciar lector serial');
            sleep(2);
            continue;
        }
        fclose($pipes[0]);

        $buffer = '';
        $streamOffset = 0;
        $readerStatus = '';
        $lastTelemetryAt = 0.0;
        $lastHttpAt = 0.0;
        $lastHttpStatus = null;
        $lastReported = '';
        $lastErrorAt = 0.0;

        while (true) {
            // Lectura no bloqueante: solo el tramo nuevo del archivo de stream.
            $chunk = '';
            clearstatcache(true, $streamFile);
            if (is_file($streamFile)) {
                $size = (int)@filesize($streamFile);
                if ($streamOffset > $size) $streamOffset = 0; // el lector reescribió/recreó el archivo
                $fh = @fopen($streamFile, 'rb');
                if ($fh !== false) {
                    fseek($fh, $streamOffset);
                    $read = stream_get_contents($fh);
                    $streamOffset = (int)ftell($fh);
                    fclose($fh);
                    if (is_string($read) && $read !== '') $chunk = $read;
                }
            }
            if ($chunk !== '') {
                $buffer .= $chunk;
                while (($pos = strpos($buffer, "\n")) !== false) {
                    $line = trim(substr($buffer, 0, $pos));
                    $buffer = substr($buffer, $pos + 1);
                    if ($line === '' || $line[0] !== '{') continue;
                    try {
                        $decoded = json_decode($line, true, 32, JSON_THROW_ON_ERROR);
                        if (!is_array($decoded)) continue;

                        if (isset($decoded['_collectorStatus'])) {
                            $readerStatus = (string)$decoded['_collectorStatus'];
                            if (isset($decoded['port']) && is_string($decoded['port']) && $decoded['port'] !== '') $currentPort = $decoded['port'];
                            $detail = (string)($decoded['detail'] ?? '');
                            logLine('Serial: '.$readerStatus.($currentPort ? " ({$currentPort})" : '').($detail ? " - {$detail}" : ''));
                            continue;
                        }

                        if (isset($decoded['estado'], $decoded['secuencia'])) {
                            processStatePayload($decoded, $ingestBase, $token, $nodeId, $lastSequenceKey, $lastEventKey, $lastLinkState);
                            $lastTelemetryAt = monoNow();
                            if ($lastError !== '') { logLine('Telemetría serial activa.'); $lastError = ''; }
                        }
                    } catch (Throwable $e) {
                        $message = $e->getMessage();
                        $now = monoNow();
                        if ($message !== $lastError || $now - $lastErrorAt > 10.0) {
                            fwrite(STDERR, '['.date('H:i:s').'] '.$message."\n");
                            $lastError = $message;
                            $lastErrorAt = $now;
                        }
                    }
                }
            }
            flushSummaries($ingestBase, $token);

            $state = proc_get_status($proc);
            if (!$state['running'] && $chunk === '' && $buffer === '') break;

            $now = monoNow();
            $serialFresh = $lastTelemetryAt > 0 && (($now - $lastTelemetryAt) * 1000) < $serialFallbackMs;

            // El respaldo WiFi cuesta hasta 1,5 s por intento cuando el SoftAP no está disponible.
            // Con telemetría USB ni se consulta; si el último intento falló, se reintenta cada 2 s
            // en vez de en cada vuelta, para no bloquear la lectura del serie.
            $httpRetryMs = ($lastHttpStatus === null || $lastHttpStatus === 'RECIBIENDO TELEMETRÍA') ? $periodMs : 2000;
            if (!$serialFresh && ($now - $lastHttpAt) * 1000 >= $httpRetryMs) {
                $lastHttpStatus = httpCycle();
                $lastHttpAt = monoNow();
            }

            // Fuente principal USB; respaldo WiFi automáticamente mientras no haya telemetría serial.
            if ($serialFresh) {
                $eff = ['RECIBIENDO TELEMETRÍA', 'SERIAL', $currentPort, 'NDJSON USB activo'];
            } elseif ($lastHttpStatus === 'RECIBIENDO TELEMETRÍA') {
                $eff = ['RECIBIENDO TELEMETRÍA', 'HTTP', 'HTTP 192.168.4.1', 'Respaldo WiFi activo'];
            } elseif ($readerStatus === 'SIN DISPOSITIVO') {
                $eff = ['SIN DISPOSITIVO', 'SERIAL', $currentPort, 'Ningún puerto serial ESP32 detectado'];
            } elseif ($lastHttpStatus === 'ERROR DE COMUNICACIÓN') {
                $eff = ['ERROR DE COMUNICACIÓN', 'HTTP', 'HTTP 192.168.4.1', 'Sin telemetría serial ni respaldo WiFi'];
            } elseif ($readerStatus === 'ERROR DE COMUNICACIÓN') {
                $eff = ['ERROR DE COMUNICACIÓN', 'SERIAL', $currentPort, 'Fallo del lector serial'];
            } elseif ($lastHttpStatus === 'SIN DATOS') {
                $eff = ['SIN DATOS', 'HTTP', 'HTTP 192.168.4.1', 'Receptor sin telemetría reciente'];
            } elseif ($readerStatus === 'CONECTADO') {
                $eff = ['SIN DATOS', 'SERIAL', $currentPort, 'Puerto abierto sin telemetría reciente'];
            } elseif ($readerStatus === '') {
                $eff = ['SIN DISPOSITIVO', 'SERIAL', $currentPort, 'Iniciando lector serial'];
            } else {
                $eff = ['SIN DATOS', 'SERIAL', $currentPort, 'Esperando telemetría USB'];
            }
            if ($eff[0].'|'.$eff[1] !== $lastReported) {
                logLine('Estado: '.$eff[0].' · '.$eff[1].($eff[2] ? ' · '.$eff[2] : '').($eff[3] ? ' — '.$eff[3] : ''));
                $lastReported = $eff[0].'|'.$eff[1];
            }
            reportSerialStatus($ingestBase, $token, $eff[0], $eff[2], $eff[1], $eff[3]);

            usleep(20000);
        }

        // Solo existen en $pipes los descriptores tipo 'pipe' (el 0, ya cerrado).
        foreach ($pipes as $p) { if (is_resource($p)) fclose($p); }
        proc_close($proc);
        // Último error del lector (redirigido a archivo) para que el reinicio no sea mudo.
        if (is_file($readerErrLog)) {
            $tail = array_slice(array_values(array_filter(array_map('trim', (array)file($readerErrLog, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES))), 'strlen'), -3);
            foreach ($tail as $t) fwrite(STDERR, '[serial-reader] '.$t."\n");
        }
        logLine('Lector serial detenido; reintentando en 2 s.');
        reportSerialStatus($ingestBase, $token, 'ERROR DE COMUNICACIÓN', $currentPort, 'SERIAL', 'Lector serial detenido; reintentando');
        sleep(2);
    }
}

echo "Fuente única HTTP de respaldo: {$stateUrl} · intervalo nominal: {$periodMs} ms\n";
reportSerialStatus($ingestBase, $token, 'SIN DATOS', 'HTTP 192.168.4.1', 'HTTP', 'Modo respaldo HTTP');

while (true) {
    $cycleStart = hrtime(true);
    $status = httpCycle();
    reportSerialStatus($ingestBase, $token, $status, 'HTTP 192.168.4.1', 'HTTP', $status === 'RECIBIENDO TELEMETRÍA' ? 'Respaldo WiFi activo' : 'Modo respaldo HTTP');
    $elapsedMs = (hrtime(true) - $cycleStart) / 1000000;
    $sleepMs = max(1, $periodMs - (int)$elapsedMs);
    usleep($sleepMs * 1000);
}
