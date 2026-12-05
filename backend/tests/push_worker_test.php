<?php
declare(strict_types=1);
require __DIR__.'/../src/core.php';
require __DIR__.'/../src/push.php';
if (PHP_SAPI !== 'cli') exit(1);
if (trim((string) appSetting('PUSH_TOKEN_KEY', '')) === '') {
    fwrite(STDERR, "PUSH_TOKEN_KEY is required for the worker test.\n");
    exit(1);
}

$passed = 0;
function check(string $name, callable $fn): void {
    global $passed;
    $fn();
    $passed++;
    echo 'PASS '.$name.PHP_EOL;
}
function same(mixed $expected, mixed $actual, string $message = ''): void {
    if ($expected !== $actual) throw new RuntimeException(($message ?: 'assertion').': expected '.var_export($expected, true).' got '.var_export($actual, true));
}
function uuid4(): string {
    $h = bin2hex(random_bytes(16));
    return substr($h, 0, 8).'-'.substr($h, 8, 4).'-4'.substr($h, 13, 3).'-'
        .dechex(8 | (hexdec(substr($h, 16, 1)) & 3)).substr($h, 17, 3).'-'.substr($h, 20, 12);
}

$createdTokens = [];
$createdOutboxes = [];
try {
    // Keep unrelated queued deliveries (from the integration run) out of this
    // isolated worker test.
    query("UPDATE push_deliveries SET available_at=DATE_ADD(UTC_TIMESTAMP(3),INTERVAL 1 DAY) WHERE status IN ('PENDING','RETRY')");
    check('retry then success preserves attempts and marks the outbox processed', function () use (&$createdTokens, &$createdOutboxes) {
        $installation = uuid4();
        $token = 'test-token-'.bin2hex(random_bytes(24));
        query('INSERT INTO device_tokens(installation_id,token_hash,token_cipher,platform,app_version) VALUES (?,?,?,?,?)',
            [$installation, hash('sha256', $token), pushEncryptToken($token), 'android', 'test']);
        $tokenId = (int) db()->lastInsertId();
        $createdTokens[] = $tokenId;
        $key = hash('sha256', 'test-retry-'.bin2hex(random_bytes(8)));
        query('INSERT INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,?)',
            [$key, 'ALERTA', 'ALERTA SÍSMICA', 'Prueba de reintento.', 'TEST', 0]);
        $outboxId = (int) db()->lastInsertId();
        $createdOutboxes[] = $outboxId;
        query('INSERT INTO push_deliveries(outbox_id,device_token_id) VALUES (?,?)', [$outboxId, $tokenId]);
        $deliveryId = (int) db()->lastInsertId();

        $sent = 0;
        $sender = function (string $received, array $outbox) use (&$sent): array {
            $message = fcmMessagePayload($received, $outbox)['message'];
            same('sismoalert_alarm_v1', $message['android']['notification']['channel_id']);
            same(true, $message['android']['notification']['default_vibrate_timings']);
            if ($sent++ === 0) return ['ok' => false, 'http' => 503, 'code' => 'UNAVAILABLE', 'invalid_token' => false, 'permanent' => false, 'retry' => true];
            return ['ok' => true, 'http' => 200, 'code' => null, 'invalid_token' => false, 'permanent' => false, 'retry' => false];
        };

        $stats1 = pushWorkerProcess(10, $sender);
        same(1, (int) query('SELECT attempts FROM push_deliveries WHERE id=?', [$deliveryId])->fetchColumn());
        same('RETRY', query('SELECT status FROM push_deliveries WHERE id=?', [$deliveryId])->fetchColumn());
        query('UPDATE push_deliveries SET available_at=DATE_SUB(UTC_TIMESTAMP(3),INTERVAL 1 SECOND) WHERE id=?', [$deliveryId]);
        $stats2 = pushWorkerProcess(10, $sender);
        same(2, (int) query('SELECT attempts FROM push_deliveries WHERE id=?', [$deliveryId])->fetchColumn());
        same('SENT', query('SELECT status FROM push_deliveries WHERE id=?', [$deliveryId])->fetchColumn());
        same(1, (int) query('SELECT COUNT(*) FROM push_outbox WHERE id=? AND processed_at IS NOT NULL', [$outboxId])->fetchColumn());
        if ($stats1['claimed'] < 1 || $stats2['sent'] < 1) throw new RuntimeException('worker did not claim/send');
    });

    check('invalid FCM token is removed together with its queued delivery', function () use (&$createdTokens, &$createdOutboxes) {
        $installation = uuid4();
        $token = 'test-token-'.bin2hex(random_bytes(24));
        query('INSERT INTO device_tokens(installation_id,token_hash,token_cipher,platform,app_version) VALUES (?,?,?,?,?)',
            [$installation, hash('sha256', $token), pushEncryptToken($token), 'android', 'test']);
        $tokenId = (int) db()->lastInsertId();
        $createdTokens[] = $tokenId;
        $key = hash('sha256', 'test-invalid-'.bin2hex(random_bytes(8)));
        query('INSERT INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,?)',
            [$key, 'NORMAL', 'SismoAlert · Estado normal', 'Prueba de token inválido.', 'TEST', 0]);
        $outboxId = (int) db()->lastInsertId();
        $createdOutboxes[] = $outboxId;
        query('INSERT INTO push_deliveries(outbox_id,device_token_id) VALUES (?,?)', [$outboxId, $tokenId]);

        pushWorkerProcess(10, fn(string $received, array $outbox): array =>
            ['ok' => false, 'http' => 404, 'code' => 'UNREGISTERED', 'invalid_token' => true, 'permanent' => true, 'retry' => false]);

        same(0, (int) query('SELECT COUNT(*) FROM device_tokens WHERE id=?', [$tokenId])->fetchColumn());
        same(0, (int) query('SELECT COUNT(*) FROM push_deliveries WHERE outbox_id=?', [$outboxId])->fetchColumn());
    });

    check('device test delivery stays marked and non-alerting', function () use (&$createdTokens, &$createdOutboxes) {
        $installation = uuid4();
        $token = 'test-token-'.bin2hex(random_bytes(24));
        query('INSERT INTO device_tokens(installation_id,token_hash,token_cipher,platform,app_version) VALUES (?,?,?,?,?)',
            [$installation, hash('sha256', $token), pushEncryptToken($token), 'android', 'test']);
        $tokenId = (int) db()->lastInsertId();
        $createdTokens[] = $tokenId;
        $key = hash('sha256', 'test-device-test-'.bin2hex(random_bytes(8)));
        query('INSERT INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,0)',
            [$key, 'NORMAL', 'PRUEBA DE NOTIFICACIONES', 'No es una alerta real.', 'DEVICE_TEST']);
        $outboxId = (int) db()->lastInsertId();
        $createdOutboxes[] = $outboxId;
        query('INSERT INTO push_deliveries(outbox_id,device_token_id) VALUES (?,?)', [$outboxId, $tokenId]);

        $stats = pushWorkerProcess(10, function (string $received, array $outbox): array {
            same('DEVICE_TEST', $outbox['source']);
            same('NORMAL', $outbox['estado']);
            $message = fcmMessagePayload($received, $outbox)['message'];
            same('1', $message['data']['test']);
            same($outbox['transition_key'], $message['data']['testId']);
            same('sismoalert_info_v1', $message['android']['notification']['channel_id']);
            same(false, $message['android']['notification']['default_vibrate_timings']);
            if (isset($message['android']['collapse_key'])) {
                throw new RuntimeException('device test must not collapse with a real notification');
            }
            return ['ok' => true, 'http' => 200, 'code' => null, 'invalid_token' => false, 'permanent' => false, 'retry' => false];
        });
        same(1, $stats['sent']);
    });

    check('duplicate transition key is idempotent', function () use (&$createdOutboxes) {
        $key = hash('sha256', 'test-duplicate-'.bin2hex(random_bytes(8)));
        query('INSERT INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,?)',
            [$key, 'ALERTA', 'ALERTA SÍSMICA', 'Duplicado.', 'TEST', 0]);
        $createdOutboxes[] = (int) db()->lastInsertId();
        $insert = query('INSERT IGNORE INTO push_outbox(transition_key,estado,title,body,source,`manual`) VALUES (?,?,?,?,?,?)',
            [$key, 'ALERTA', 'ALERTA SÍSMICA', 'Duplicado.', 'TEST', 0]);
        same(0, $insert->rowCount());
        same(1, (int) query('SELECT COUNT(*) FROM push_outbox WHERE transition_key=?', [$key])->fetchColumn());
    });

    echo $passed.' push worker checks passed.'.PHP_EOL;
} finally {
    foreach ($createdOutboxes as $id) query('DELETE FROM push_outbox WHERE id=?', [$id]);
    foreach ($createdTokens as $id) query('DELETE FROM device_tokens WHERE id=?', [$id]);
}
