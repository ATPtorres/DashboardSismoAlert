<?php
declare(strict_types=1);
require __DIR__.'/../src/core.php';
require __DIR__.'/../src/push.php';
if (PHP_SAPI !== 'cli') exit(1);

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

putenv('PUSH_TOKEN_KEY='.str_repeat('ab', 32));

check('push copy distinguishes manual and experimental vibration alert', function () {
    same('ALERTA MANUAL', pushCopy('ALERTA', true)['title']);
    same('VIBRACIÓN ANÓMALA', pushCopy('ALERTA', false)['title']);
    if (!str_contains(pushCopy('ALERTA', false)['body'], 'No es predicción ni aviso oficial')) {
        throw new RuntimeException('experimental alert disclaimer is missing');
    }
    same('SismoAlert · Estado normal', pushCopy('NORMAL')['title']);
});

check('token ciphertext round-trips and tampering is rejected', function () {
    $token = 'fcm-token:APA91b_example-value_1234567890';
    $blob = pushEncryptToken($token);
    same($token, pushDecryptToken($blob));
    $raw = base64_decode($blob, true);
    $raw[strlen($raw) - 1] = chr(ord($raw[strlen($raw) - 1]) ^ 1);
    try {
        pushDecryptToken(base64_encode($raw));
        throw new RuntimeException('tampered ciphertext was accepted');
    } catch (RuntimeException $e) {
        if ($e->getMessage() === 'tampered ciphertext was accepted') throw $e;
    }
});

check('FCM result classification separates retry, permanent and invalid token', function () {
    $ok = classifyFcmResult(200, '{}');
    same(true, $ok['ok']);
    same(false, $ok['retry']);
    $unregistered = classifyFcmResult(404, '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}');
    same(true, $unregistered['invalid_token']);
    same(false, $unregistered['retry']);
    $invalidArgument = classifyFcmResult(400, '{"error":{"status":"INVALID_ARGUMENT"}}');
    same(false, $invalidArgument['invalid_token']);
    same(true, $invalidArgument['permanent']);
    same(false, $invalidArgument['retry']);
    $transient = classifyFcmResult(503, '{}');
    same(true, $transient['retry']);
    $network = classifyFcmResult(0, '');
    same(true, $network['retry']);
});

check('retry backoff is bounded', function () {
    same(15, pushRetryDelaySeconds(1));
    same(30, pushRetryDelaySeconds(2));
    same(1920, pushRetryDelaySeconds(8));
    same(1920, pushRetryDelaySeconds(20));
});

check('Firebase JWT segments use base64url without padding', function () {
    same('eyJhIjoxfQ', firebaseBase64(['a' => 1]));
});

echo $passed.' push logic checks passed.'.PHP_EOL;
