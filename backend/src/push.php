<?php
declare(strict_types=1);

/**
 * Push notification support: anonymous installation token registration,
 * authoritative state-transition outbox and FCM HTTP v1 delivery.
 *
 * This file intentionally contains no credentials. Firebase service-account
 * material is read from environment variables or xampp.local.php outside Git.
 */

function pushClientIpHash(): string {
    return hash('sha256', 'push-ip:'.($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
}

function pushKey(): string {
    $raw = trim((string) appSetting('PUSH_TOKEN_KEY', ''));
    if ($raw === '') fail(503, 'PUSH_UNAVAILABLE', 'Las notificaciones push no están configuradas.');
    $key = preg_match('/^[a-f0-9]{64}$/iD', $raw) ? hex2bin($raw) : base64_decode($raw, true);
    if (!is_string($key) || strlen($key) !== 32) fail(503, 'PUSH_UNAVAILABLE', 'Clave de cifrado push inválida.');
    return $key;
}

function pushEncryptToken(string $token): string {
    $key = pushKey();
    $iv = random_bytes(12);
    $tag = '';
    $cipher = openssl_encrypt($token, 'aes-256-gcm', $key, OPENSSL_RAW_DATA, $iv, $tag, '', 16);
    if ($cipher === false || strlen($tag) !== 16) throw new RuntimeException('PUSH_ENCRYPT_FAILED');
    return base64_encode($iv.$tag.$cipher);
}

function pushDecryptToken(string $blob): string {
    $raw = base64_decode($blob, true);
    if (!is_string($raw) || strlen($raw) < 29) throw new RuntimeException('PUSH_DECRYPT_FAILED');
    $iv = substr($raw, 0, 12);
    $tag = substr($raw, 12, 16);
    $cipher = substr($raw, 28);
    $plain = openssl_decrypt($cipher, 'aes-256-gcm', pushKey(), OPENSSL_RAW_DATA, $iv, $tag);
    if (!is_string($plain) || $plain === '') throw new RuntimeException('PUSH_DECRYPT_FAILED');
    return $plain;
}

function pushRateLimit(string $key, int $limit, int $windowSeconds): void {
    $bucket = hash('sha256', $key);
    $window = max(1, $windowSeconds);
    transaction(function () use ($bucket, $limit, $window) {
        query('INSERT IGNORE INTO push_rate_limits(bucket,attempts,expires_at) VALUES (?,0,DATE_ADD(UTC_TIMESTAMP(3),INTERVAL '.$window.' SECOND))', [$bucket]);
        $r = query('SELECT attempts,expires_at<=UTC_TIMESTAMP(3) AS expired FROM push_rate_limits WHERE bucket=? FOR UPDATE', [$bucket])->fetch();
        if ($r['expired']) {
            query('UPDATE push_rate_limits SET attempts=1,expires_at=DATE_ADD(UTC_TIMESTAMP(3),INTERVAL '.$window.' SECOND) WHERE bucket=?', [$bucket]);
        } elseif ((int) $r['attempts'] >= $limit) {
            fail(429, 'RATE_LIMIT', 'Demasiados intentos. Espere unos minutos.');
        } else {
            query('UPDATE push_rate_limits SET attempts=attempts+1 WHERE bucket=?', [$bucket]);
        }
    });
}

/** Minimal, anonymous installation registration. No user, sector or location is stored. */
function pushRegisterEndpoint(): never {
    $b = body();
    noExtra($b, ['installationId', 'token', 'platform', 'appVersion']);
    $installation = $b['installationId'] ?? null;
    if (!is_string($installation) || !preg_match('/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/iD', $installation)) {
        fail(400, 'INVALID_INSTALLATION', 'Identificador de instalación inválido.');
    }
    $token = $b['token'] ?? null;
    if (!is_string($token) || strlen($token) < 20 || strlen($token) > 512 || !preg_match('/^[A-Za-z0-9_:.=\-]+$/D', $token)) {
        fail(400, 'INVALID_TOKEN', 'Token de notificaciones inválido.');
    }
    $platform = $b['platform'] ?? 'android';
    if (!in_array($platform, ['android', 'ios'], true)) fail(400, 'INVALID_PLATFORM', 'Plataforma inválida.');
    $appVersion = $b['appVersion'] ?? '';
    if (!is_string($appVersion) || strlen($appVersion) > 32 || ($appVersion !== '' && !preg_match('/^[A-Za-z0-9._+\-]+$/D', $appVersion))) {
        fail(400, 'INVALID_APP_VERSION', 'Versión de aplicación inválida.');
    }

    pushRateLimit('push-ip:'.pushClientIpHash(), 30, 600);
    pushRateLimit('push-install:'.hash('sha256', strtolower($installation)), 10, 3600);

    $maxDevices = max(1, min(1000000, (int) appSetting('PUSH_MAX_DEVICES', 20000)));
    if ((int) query('SELECT COUNT(*) FROM device_tokens WHERE revoked_at IS NULL')->fetchColumn() >= $maxDevices) {
        fail(503, 'PUSH_CAPACITY', 'El registro de notificaciones está lleno.');
    }

    $hash = hash('sha256', $token);
    $cipher = pushEncryptToken($token);
    transaction(function () use ($installation, $hash, $cipher, $platform, $appVersion) {
        // A token belongs to exactly one installation. Re-registering it moves it.
        query('DELETE FROM device_tokens WHERE token_hash=? AND installation_id<>?', [$hash, $installation]);
        query('INSERT INTO device_tokens(installation_id,token_hash,token_cipher,platform,app_version,last_seen_at) VALUES (?,?,?,?,?,UTC_TIMESTAMP(3)) '
            .'ON DUPLICATE KEY UPDATE token_hash=VALUES(token_hash),token_cipher=VALUES(token_cipher),platform=VALUES(platform),app_version=VALUES(app_version),last_seen_at=UTC_TIMESTAMP(3),revoked_at=NULL,failure_count=0',
            [$installation, $hash, $cipher, $platform, $appVersion]);
    });
    reply(['registered' => true]);
}

/** Revocation is idempotent and requires both the installation ID and its token. */
function pushRevokeEndpoint(): never {
    $b = body();
    noExtra($b, ['installationId', 'token']);
    $installation = $b['installationId'] ?? null;
    if (!is_string($installation) || !preg_match('/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/iD', $installation)) {
        fail(400, 'INVALID_INSTALLATION', 'Identificador de instalación inválido.');
    }
    $token = $b['token'] ?? null;
    if (!is_string($token) || strlen($token) < 20 || strlen($token) > 512) fail(400, 'INVALID_TOKEN', 'Token de notificaciones inválido.');
    pushRateLimit('push-revoke-ip:'.pushClientIpHash(), 30, 600);

    // Hard delete removes ciphertext and, by cascade, any queued delivery.
    query('DELETE FROM device_tokens WHERE installation_id=? AND token_hash=?', [$installation, hash('sha256', $token)]);
    reply(['revoked' => true]);
}

/** Enqueue a self-test for only the calling installation. */
function pushTestEndpoint(): never {
    $b=body();noExtra($b,['installationId']);
    $installation=$b['installationId']??null;
    if(!is_string($installation)||!preg_match('/^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/iD',$installation))
        fail(400,'INVALID_INSTALLATION','Identificador de instalación inválido.');
    pushRateLimit('push-test-ip:'.pushClientIpHash(),10,600);
    pushRateLimit('push-test-install:'.hash('sha256',strtolower($installation)),1,60);
    if(!query('SELECT id FROM device_tokens WHERE installation_id=? AND revoked_at IS NULL',[$installation])->fetch())
        fail(404,'PUSH_DEVICE_NOT_REGISTERED','Este dispositivo no tiene notificaciones registradas.');
    if(!pushConfigured())fail(503,'PUSH_UNAVAILABLE','Las notificaciones push no están configuradas.');
    $testId=bin2hex(random_bytes(32));
    transaction(function()use($installation,$testId){
        $device=query('SELECT id FROM device_tokens WHERE installation_id=? AND revoked_at IS NULL FOR UPDATE',[$installation])->fetch();
        if(!$device)fail(404,'PUSH_DEVICE_NOT_REGISTERED','Este dispositivo no tiene notificaciones registradas.');
        query('INSERT INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,0)',
            [$testId,'NORMAL','PRUEBA DE NOTIFICACIONES','Prueba del dispositivo. No es una alerta real.','DEVICE_TEST']);
        query('INSERT INTO push_deliveries(outbox_id,device_token_id) VALUES (?,?)',[db()->lastInsertId(),$device['id']]);
    });
    reply(['queued'=>true,'testId'=>$testId],202);
}

function pushCopy(string $estado, bool $manual = false): array {
    if ($estado === 'ALERTA') {
        return $manual
            ? ['title' => 'ALERTA MANUAL', 'body' => 'Alerta emitida por administración. Abre SismoAlert.']
            : ['title' => 'VIBRACIÓN ANÓMALA', 'body' => 'El sensor reporta una vibración sobre el criterio configurado. No es predicción ni aviso oficial. Abre SismoAlert.'];
    }
    return ['title' => 'SismoAlert · Estado normal', 'body' => 'El sistema volvió al estado normal.'];
}

/**
 * Called inside the ingestion/manual-alert transaction. publicStatus() remains
 * the single authoritative definition of alert state. Failures are logged but
 * never roll back the authoritative ingest.
 */
function recordPublicStatusTransition(string $sourceKey, string $source = 'SUMMARY', bool $manual = false): void {
    try {
        $current = (string) (publicStatus()['estado'] ?? '');
        if (!in_array($current, ['NORMAL', 'ALERTA'], true)) return;

        $existing = query('SELECT estado FROM push_state WHERE id=1 FOR UPDATE')->fetch();
        if (!$existing) {
            // Do not notify on the very first observation after a manual setup.
            query('INSERT IGNORE INTO push_state(id,estado,updated_at) VALUES (1,?,UTC_TIMESTAMP(3))', [$current]);
            return;
        }
        if ($existing['estado'] === $current) return;

        $updated = query('UPDATE push_state SET estado=?,updated_at=UTC_TIMESTAMP(3) WHERE id=1 AND estado=?', [$current, $existing['estado']]);
        if ($updated->rowCount() !== 1) return;

        $copy = pushCopy($current, $manual);
        $transitionKey = hash('sha256', $sourceKey.'|'.$current);
        $inserted = query('INSERT IGNORE INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,?)',
            [$transitionKey, $current, $copy['title'], $copy['body'], substr($source, 0, 40), $manual ? 1 : 0]);
        if ($inserted->rowCount() !== 1) return;

        $outboxId = (int) db()->lastInsertId();
        query('INSERT IGNORE INTO push_deliveries(outbox_id,device_token_id) '
            .'SELECT ?,id FROM device_tokens WHERE revoked_at IS NULL', [$outboxId]);
    } catch (Throwable $e) {
        error_log('Push transition skipped: '.get_class($e));
    }
}

function pushHttpRequest(string $url, string $method, array $headers, ?string $body = null, int $timeout = 10): array {
    $headerLines = implode("\r\n", $headers);
    $context = stream_context_create([
        'http' => [
            'method' => $method,
            'header' => $headerLines,
            'content' => $body ?? '',
            'timeout' => $timeout,
            'ignore_errors' => true,
        ],
        'ssl' => [
            'verify_peer' => true,
            'verify_peer_name' => true,
        ],
    ]);
    $raw = @file_get_contents($url, false, $context);
    $status = 0;
    foreach ($http_response_header ?? [] as $line) {
        if (preg_match('#^HTTP/\S+\s+(\d{3})#', $line, $m)) $status = (int) $m[1];
    }
    return ['status' => $status, 'body' => $raw === false ? '' : $raw];
}

function firebaseConfig(): array {
    $project = trim((string) appSetting('FIREBASE_PROJECT_ID', ''));
    $email = trim((string) appSetting('FIREBASE_CLIENT_EMAIL', ''));
    $privateKey = str_replace('\\n', "\n", (string) appSetting('FIREBASE_PRIVATE_KEY', ''));
    if ($project === '' || $email === '' || trim($privateKey) === '') throw new RuntimeException('FCM_NOT_CONFIGURED');
    if (openssl_pkey_get_private($privateKey) === false) throw new RuntimeException('FCM_KEY_INVALID');
    return [
        'project' => $project,
        'email' => $email,
        'private_key' => $privateKey,
        'key_id' => trim((string) appSetting('FIREBASE_PRIVATE_KEY_ID', '')),
    ];
}

function pushConfigured(): bool {
    try {
        firebaseConfig();
        return true;
    } catch (Throwable) {
        return false;
    }
}

function firebaseBase64(array $value): string {
    return rtrim(strtr(base64_encode(json_encode($value, JSON_THROW_ON_ERROR | JSON_UNESCAPED_SLASHES)), '+/', '-_'), '=');
}

function firebaseAccessToken(): string {
    static $token = null;
    static $expiresAt = 0;
    if ($token !== null && time() < $expiresAt - 60) return $token;

    $cfg = firebaseConfig();
    $now = time();
    $header = ['alg' => 'RS256', 'typ' => 'JWT'];
    if ($cfg['key_id'] !== '') $header['kid'] = $cfg['key_id'];
    $claims = [
        'iss' => $cfg['email'],
        'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
        'aud' => 'https://oauth2.googleapis.com/token',
        'iat' => $now,
        'exp' => $now + 3600,
    ];
    $unsigned = firebaseBase64($header).'.'.firebaseBase64($claims);
    $signature = '';
    if (!openssl_sign($unsigned, $signature, $cfg['private_key'], OPENSSL_ALGO_SHA256)) {
        throw new RuntimeException('FCM_SIGN_FAILED');
    }
    $assertion = $unsigned.'.'.rtrim(strtr(base64_encode($signature), '+/', '-_'), '=');
    $oauthUrl = (string) appSetting('FCM_OAUTH_URL', 'https://oauth2.googleapis.com/token');
    $response = pushHttpRequest($oauthUrl, 'POST', ['Content-Type: application/x-www-form-urlencoded'], http_build_query([
        'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        'assertion' => $assertion,
    ]));
    if ($response['status'] !== 200) throw new RuntimeException('FCM_OAUTH_HTTP_'.$response['status']);
    $json = json_decode($response['body'], true);
    if (!is_array($json) || !is_string($json['access_token'] ?? null)) throw new RuntimeException('FCM_OAUTH_INVALID');
    $token = $json['access_token'];
    $expiresAt = $now + max(60, (int) ($json['expires_in'] ?? 3600));
    return $token;
}

function classifyFcmResult(int $status, string $body): array {
    $code = null;
    $json = json_decode($body, true);
    if (is_array($json)) {
        $details = $json['error']['details'] ?? [];
        if (is_array($details)) {
            foreach ($details as $detail) {
                if (is_array($detail) && is_string($detail['errorCode'] ?? null)) {
                    $code = $detail['errorCode'];
                    break;
                }
            }
        }
        if ($code === null && is_string($json['error']['status'] ?? null)) $code = $json['error']['status'];
    }
    $invalid = in_array($code, ['UNREGISTERED', 'SENDER_ID_MISMATCH'], true);
    // 400/404 are permanent for this payload, but are not proof that the token
    // is invalid; keep the token and mark the delivery dead instead.
    $permanent = $status === 400 || $status === 404 || $invalid;
    $retry = !$invalid && !$permanent && ($status === 0 || $status === 401 || $status === 403 || $status === 408 || $status === 429 || $status >= 500);
    return ['ok' => $status === 200, 'http' => $status, 'code' => $code, 'invalid_token' => $invalid, 'permanent' => $permanent, 'retry' => $retry];
}

function fcmMessagePayload(string $token, array $outbox): array {
    $estado = (string) $outbox['estado'];
    $transition = (string) $outbox['transition_key'];
    $sequence = (string) ($outbox['outbox_id'] ?? $outbox['id'] ?? '');
    $transitionAt = isset($outbox['created_at']) && $outbox['created_at']
        ? str_replace(' ', 'T', (string) $outbox['created_at']).'Z'
        : gmdate('c');
    $data = [
        'estado' => $estado,
        'transitionId' => $transition,
        'sequence' => $sequence,
        'sentAt' => gmdate('c'),
        'transitionAt' => $transitionAt,
        'manual' => !empty($outbox['manual']) ? '1' : '0',
    ];
    $deviceTest = ($outbox['source'] ?? '') === 'DEVICE_TEST';
    if ($deviceTest) {
        $data['test'] = '1';
        $data['testId'] = $transition;
    }
    $androidNotification = [
        'channel_id' => !$deviceTest && $estado === 'ALERTA' ? 'sismoalert_alarm_v1' : 'sismoalert_info_v1',
        'icon' => 'ic_stat_sismo',
        'color' => '#0F172A',
        'tag' => $transition,
        'visibility' => 'PUBLIC',
        'notification_priority' => !$deviceTest && $estado === 'ALERTA' ? 'PRIORITY_MAX' : 'PRIORITY_DEFAULT',
        'default_vibrate_timings' => !$deviceTest && $estado === 'ALERTA',
    ];
    $android = [
        'priority' => 'HIGH',
        'ttl' => '3600s',
        'notification' => $androidNotification,
    ];
    // Collapsing is only safe for the return-to-normal notice. Every alert
    // transition must stay independently deliverable.
    if (!$deviceTest && $estado !== 'ALERTA') $android['collapse_key'] = 'sismoalert_normal';
    return [
        'message' => [
            'token' => $token,
            'notification' => ['title' => (string) $outbox['title'], 'body' => (string) $outbox['body']],
            'data' => $data,
            'android' => $android,
        ],
    ];
}

function fcmSendNotification(string $token, array $outbox): array {
    $cfg = firebaseConfig();
    $access = firebaseAccessToken();
    $payload = fcmMessagePayload($token, $outbox);
    $base = rtrim((string) appSetting('FCM_BASE_URL', 'https://fcm.googleapis.com'), '/');
    $url = $base.'/v1/projects/'.rawurlencode($cfg['project']).'/messages:send';
    $response = pushHttpRequest($url, 'POST', ['Authorization: Bearer '.$access, 'Content-Type: application/json'], json_encode($payload, JSON_THROW_ON_ERROR));
    return classifyFcmResult($response['status'], $response['body']);
}

function pushRetryDelaySeconds(int $attempts): int {
    return min(3600, 15 * (2 ** min(7, max(0, $attempts - 1))));
}

/**
 * Claim and deliver due messages. $sender is an optional test seam:
 * fn(string $token, array $outbox): array with the same shape as classifyFcmResult().
 */
function pushWorkerProcess(int $limit = 50, ?callable $sender = null): array {
    $limit = max(1, min(200, $limit));
    if ($sender === null) firebaseConfig();

    query("UPDATE push_deliveries SET status='RETRY',locked_until=NULL,updated_at=UTC_TIMESTAMP(3) WHERE status='PROCESSING' AND locked_until<UTC_TIMESTAMP(3)");

    $claimed = transaction(function () use ($limit) {
        $ids = query("SELECT id FROM push_deliveries WHERE status IN ('PENDING','RETRY') AND available_at<=UTC_TIMESTAMP(3) "
            ."AND (locked_until IS NULL OR locked_until<UTC_TIMESTAMP(3)) ORDER BY available_at,id LIMIT ".$limit)->fetchAll();
        $claimedIds = [];
        foreach ($ids as $row) {
            $updated = query("UPDATE push_deliveries SET status='PROCESSING',locked_until=DATE_ADD(UTC_TIMESTAMP(3),INTERVAL 120 SECOND),updated_at=UTC_TIMESTAMP(3) "
                ."WHERE id=? AND status IN ('PENDING','RETRY')", [$row['id']]);
            if ($updated->rowCount() === 1) $claimedIds[] = (int) $row['id'];
        }
        if (!$claimedIds) return [];
        $marks = implode(',', array_fill(0, count($claimedIds), '?'));
        return query('SELECT d.id,d.device_token_id,d.attempts,o.id AS outbox_id,o.estado,o.title,o.body,o.transition_key,o.source,o.`manual`,o.created_at,t.token_hash,t.token_cipher '
            .'FROM push_deliveries d JOIN push_outbox o ON o.id=d.outbox_id JOIN device_tokens t ON t.id=d.device_token_id '
            .'WHERE d.id IN ('.$marks.')', $claimedIds)->fetchAll();
    });

    $stats = ['claimed' => count($claimed), 'sent' => 0, 'retry' => 0, 'dead' => 0, 'invalid_tokens' => 0];
    foreach ($claimed as $delivery) {
        try {
            $token = pushDecryptToken((string) $delivery['token_cipher']);
        } catch (Throwable) {
            query('DELETE FROM device_tokens WHERE id=?', [$delivery['device_token_id']]);
            $stats['invalid_tokens']++;
            $stats['dead']++;
            continue;
        }

        try {
            $result = $sender === null
                ? fcmSendNotification($token, $delivery)
                : $sender($token, $delivery);
        } catch (Throwable $e) {
            $result = ['ok' => false, 'http' => 0, 'code' => 'NETWORK', 'invalid_token' => false, 'permanent' => false, 'retry' => true];
        }
        $attempts = (int) $delivery['attempts'] + 1;
        $http = ((int) ($result['http'] ?? 0)) ?: null;
        $code = isset($result['code']) ? substr((string) $result['code'], 0, 64) : null;

        if (!empty($result['ok'])) {
            query("UPDATE push_deliveries SET status='SENT',attempts=?,last_http_status=?,last_error_code=NULL,locked_until=NULL,sent_at=UTC_TIMESTAMP(3),updated_at=UTC_TIMESTAMP(3) WHERE id=?",
                [$attempts, $http, $delivery['id']]);
            $stats['sent']++;
        } elseif (!empty($result['invalid_token'])) {
            query('DELETE FROM device_tokens WHERE id=?', [$delivery['device_token_id']]);
            $stats['invalid_tokens']++;
            $stats['dead']++;
        } elseif (!empty($result['retry']) && $attempts < 8) {
            $delay = pushRetryDelaySeconds($attempts);
            query("UPDATE push_deliveries SET status='RETRY',attempts=?,last_http_status=?,last_error_code=?,locked_until=NULL,available_at=DATE_ADD(UTC_TIMESTAMP(3),INTERVAL ".$delay." SECOND),updated_at=UTC_TIMESTAMP(3) WHERE id=?",
                [$attempts, $http, $code, $delivery['id']]);
            $stats['retry']++;
        } else {
            query("UPDATE push_deliveries SET status='DEAD',attempts=?,last_http_status=?,last_error_code=?,locked_until=NULL,updated_at=UTC_TIMESTAMP(3) WHERE id=?",
                [$attempts, $http, $code, $delivery['id']]);
            $stats['dead']++;
        }
    }

    query("UPDATE push_outbox o SET processed_at=UTC_TIMESTAMP(3) WHERE o.processed_at IS NULL "
        ."AND NOT EXISTS (SELECT 1 FROM push_deliveries d WHERE d.outbox_id=o.id AND d.status IN ('PENDING','RETRY','PROCESSING'))");

    return $stats;
}
