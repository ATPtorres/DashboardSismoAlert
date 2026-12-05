<?php
declare(strict_types=1);
require __DIR__.'/../src/core.php';
if(PHP_SAPI!=='cli') exit(1);
// Bounded operator maintenance. Run hourly; no work on the ESP32.
$deleted=[];
foreach(['telemetry_summaries'=>7,'events'=>90,'audit_logs'=>90] as $table=>$days) {
    $column=$table==='audit_logs'?'created_at':'ingested_at';
    $deleted[$table]=query("DELETE FROM $table WHERE $column<DATE_SUB(UTC_TIMESTAMP(3),INTERVAL $days DAY) LIMIT 1000")->rowCount();
}
query('DELETE FROM sessions WHERE expires_at<UTC_TIMESTAMP(3) LIMIT 1000');
query('DELETE FROM login_attempts WHERE expires_at<UTC_TIMESTAMP(3) LIMIT 1000');
// Push data is bounded too: no token ciphertext or delivery history is kept
// indefinitely. Missing migration 004 must not break the rest of retention.
try {
    $deleted['push_rate_limits']=query('DELETE FROM push_rate_limits WHERE expires_at<UTC_TIMESTAMP(3) LIMIT 1000')->rowCount();
    $deleted['push_deliveries']=query("DELETE FROM push_deliveries WHERE (status='SENT' AND sent_at<DATE_SUB(UTC_TIMESTAMP(3),INTERVAL 90 DAY)) OR (status='DEAD' AND updated_at<DATE_SUB(UTC_TIMESTAMP(3),INTERVAL 30 DAY)) LIMIT 1000")->rowCount();
    $deleted['push_outbox']=query('DELETE FROM push_outbox WHERE processed_at IS NOT NULL AND processed_at<DATE_SUB(UTC_TIMESTAMP(3),INTERVAL 90 DAY) LIMIT 1000')->rowCount();
    $deleted['device_tokens']=query('DELETE FROM device_tokens WHERE revoked_at IS NOT NULL AND revoked_at<DATE_SUB(UTC_TIMESTAMP(3),INTERVAL 90 DAY) LIMIT 1000')->rowCount();
} catch(Throwable $e) {
    error_log('Push retention skipped: '.get_class($e));
}
echo json_encode(['deleted'=>$deleted,'batchLimit'=>1000]),PHP_EOL;
