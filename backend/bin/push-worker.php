<?php
declare(strict_types=1);
require __DIR__.'/../src/core.php';
require __DIR__.'/../src/push.php';
if (PHP_SAPI !== 'cli') exit(1);

// Long-running outbox sender. It contains no credentials: FCM and the token
// encryption key are read from the environment or xampp.local.php outside Git.
$once = in_array('--once', $argv, true) || in_array('--once', $_SERVER['argv'] ?? [], true);
$interval = max(1, (int) (appSetting('PUSH_WORKER_INTERVAL', 5) ?: 5));
$warned = false;

do {
    try {
        if (!pushConfigured()) {
            if (!$warned) {
                fwrite(STDERR, "push worker: FCM no está configurado; esperando configuración.\n");
                $warned = true;
            }
        } else {
            $stats = pushWorkerProcess(50);
            if ($stats['claimed'] > 0) {
                echo json_encode(['at' => gmdate('c'), 'stats' => $stats], JSON_THROW_ON_ERROR), PHP_EOL;
            }
        }
    } catch (Throwable $e) {
        // Codes only: never log token values, payload contents or credentials.
        error_log('push worker: '.get_class($e).' '.substr($e->getMessage(), 0, 160));
    }
    if ($once) break;
    sleep($interval);
} while (true);
