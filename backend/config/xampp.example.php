<?php
declare(strict_types=1);

/*
 * Copia este archivo como xampp.local.php.
 * XAMPP suele iniciar MariaDB con root sin contraseña; configura una clave
 * o un usuario dedicado si el equipo no es exclusivamente de desarrollo local.
 */
return [
    'DB_HOST' => '127.0.0.1',
    'MYSQL_DATABASE' => 'sismoalert',
    'MYSQL_USER' => 'root',
    'MYSQL_PASSWORD' => '',
    'APP_ORIGIN' => 'http://localhost',
    'DEMO_ENABLED' => 'false',
    'COLLECTOR_SOURCE' => 'serial',
    'SERIAL_PORT' => 'AUTO',
    'SERIAL_BAUD' => 115200,
    'SERIAL_FALLBACK_MS' => 8000,
    'ESP32_STATE_URL' => 'http://192.168.4.1/api/estado',
    'COLLECTOR_INGEST_URL' => 'http://localhost/DashboardSismoAlert/internal/v1',
    'DEVICE_GATEWAY_ID' => 'esp32-receptor-v3',
    'DEVICE_NODE_ID' => '1',
    'DEVICE_TOKEN' => '',
    'COLLECTOR_INTERVAL_MS' => 250,
];
