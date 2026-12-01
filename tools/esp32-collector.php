<?php
declare(strict_types=1);

require __DIR__.'/../backend/src/core.php';

if (PHP_SAPI !== 'cli') { http_response_code(404); exit(1); }
$stateUrl = (string)appSetting('ESP32_STATE_URL', 'http://192.168.4.1/api/estado');
$ingestBase = rtrim((string)appSetting('COLLECTOR_INGEST_URL', 'http://localhost/DashboardSismoAlert/internal/v1'), '/');
$token = (string)appSetting('DEVICE_TOKEN', '');
$gatewayId = (string)appSetting('DEVICE_GATEWAY_ID', 'esp32-receptor-v3');
$nodeId = (string)appSetting('DEVICE_NODE_ID', '1');
$periodMs = max(100, min(2000, (int)appSetting('COLLECTOR_INTERVAL_MS', 250)));

if (!preg_match('/^[a-f0-9]{64}$/D', $token)) {
    fwrite(STDERR, "Configure DEVICE_TOKEN en backend/config/xampp.local.php.\n");
    exit(2);
}
if (!filter_var($stateUrl, FILTER_VALIDATE_URL) || !filter_var($ingestBase, FILTER_VALIDATE_URL)) {
    fwrite(STDERR, "ESP32_STATE_URL o COLLECTOR_INGEST_URL no es una URL válida.\n");
    exit(2);
}

function httpJson(string $url, ?array $payload, string $token = '', float $timeout = 2.0): array {
    $headers = ['Accept: application/json'];
    $options = ['method' => $payload === null ? 'GET' : 'POST', 'timeout' => $timeout, 'ignore_errors' => true];
    if ($payload !== null) {
        $headers[] = 'Content-Type: application/json';
        $options['content'] = json_encode($payload, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES);
    }
    if ($token !== '') $headers[] = 'Authorization: Bearer '.$token;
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
    return ['latitude'=>$lat, 'longitude'=>$lon, 'source'=>'FIRMWARE_CONFIG', 'physicalInstallationVerified'=>false];
}

function eventType(string $state): ?string {
    return match ($state) {
        'ALERTA' => 'ANOMALIA',
        'NORMAL' => 'NORMAL',
        'ERROR_SENSOR' => 'ERROR_SENSOR',
        'REFERENCIA' => 'CALIBRANDO',
        default => null,
    };
}

function postBatch(string $base, string $path, string $token, array $item): void {
    $ack = httpJson($base.$path, ['schemaVersion'=>1, 'items'=>[$item]], $token, 2.0);
    if (($ack['committed'] ?? false) !== true || ($ack['ackType'] ?? '') !== 'MYSQL_COMMIT') {
        throw new RuntimeException('El backend no confirmó COMMIT en MySQL.');
    }
}

$lastSequenceKey = null;
$lastEventKey = null;
$started = hrtime(true);
$lastError = '';
echo "SismoAlert ESP32 V3 collector activo. Fuente: {$stateUrl}\n";
echo "Destino: {$ingestBase} · intervalo nominal: {$periodMs} ms\n";
echo "Gateway: {$gatewayId} · nodo: {$nodeId} · origen: REAL\n";
echo "Ctrl+C para detener. La alarma del ESP32 no depende de este proceso.\n";

while (true) {
    $cycleStart = hrtime(true);
    try {
        $s = httpJson($stateUrl, null, '', 1.5);
        if (($s['origen'] ?? null) !== 'SENSOR' || !is_int($s['arranque'] ?? null) || !is_int($s['secuencia'] ?? null)) {
            throw new RuntimeException('El JSON no coincide con SismoAlert Integral V3.');
        }
        if (($s['hayDatos'] ?? false) === true && $s['arranque'] > 0 && $s['secuencia'] > 0) {
            $boot = (string)$s['arranque'];
            $sequence = $s['secuencia'];
            $sequenceKey = $boot.':'.$sequence;
            $axes = [
                'x'=>numberValue($s, 'ax', -16, 16),
                'y'=>numberValue($s, 'ay', -16, 16),
                'z'=>numberValue($s, 'az', -16, 16),
            ];
            $link = ($s['enlace'] ?? false) === true;
            $sampleAgeMs = max(0, (int)($s['antiguedadMs'] ?? 0));
            $sensorOk = ($s['sensorOK'] ?? false) === true;
            $validAxes = $axes['x'] !== null && $axes['y'] !== null && $axes['z'] !== null;
            $valid = $link && $sensorOk && $validAxes;
            $loc = locationSnapshot($s);
            if ($sequenceKey !== $lastSequenceKey && $link && $sampleAgeMs <= 2500) {
                $summary = [
                    'nodeId'=>$nodeId,
                    'nodeBootId'=>$boot,
                    'sequence'=>$sequence,
                    'origin'=>'REAL',
                    'drill'=>false,
                    // V3 exposes emitter uptime, not receiver uptime. Zero means gateway uptime unavailable.
                    'receivedAtGatewayUptimeMs'=>0,
                    'emitterUptimeMs'=>max(0, (int)($s['tiempoEmisorMs'] ?? 0)),
                    'ageAtObservationMs'=>0,
                    'valid'=>$valid,
                    'accelerationG'=>$valid ? $axes : null,
                    'detectionState'=>(string)($s['estado'] ?? 'DESCONOCIDO'),
                    'link'=>$link,
                    'sensorOK'=>$sensorOk,
                    'referenceReady'=>(($s['referenciaLista'] ?? false) === true),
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
                postBatch($ingestBase, '/ingest/summaries', $token, $summary);
                $lastSequenceKey = $sequenceKey;
            }

            $eventNumber = max(0, (int)($s['evento'] ?? 0));
            $eventKey = $boot.':'.$eventNumber;
            $type = eventType((string)($s['estado'] ?? ''));
            if ($eventNumber > 0 && $type !== null && $eventKey !== $lastEventKey) {
                $event = [
                    'id'=>$eventKey,
                    'nodeId'=>$nodeId,
                    'nodeBootId'=>$boot,
                    'sequence'=>$eventNumber,
                    'type'=>$type,
                    'origin'=>'REAL',
                    'drill'=>false,
                    // The V3 endpoint does not expose the event's own timestamp.
                    'receivedAtGatewayUptimeMs'=>0,
                    'freshness'=>'CURRENT',
                    'locationSnapshot'=>$loc,
                    'profileId'=>null,
                    'timeSource'=>'UNSYNCED',
                    'utc'=>null,
                ];
                postBatch($ingestBase, '/ingest/events', $token, $event);
                $lastEventKey = $eventKey;
            }
            if ($lastError !== '') { echo "Conexión recuperada; ingestión REAL activa.\n"; $lastError = ''; }
        }
    } catch (Throwable $e) {
        $message = $e->getMessage();
        if ($message !== $lastError) {
            fwrite(STDERR, '['.date('H:i:s').'] '.$message."\n");
            $lastError = $message;
        }
    }
    $elapsedMs = (hrtime(true) - $cycleStart) / 1000000;
    $sleepMs = max(1, $periodMs - (int)$elapsedMs);
    usleep($sleepMs * 1000);
}
