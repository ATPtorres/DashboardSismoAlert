<?php
declare(strict_types=1);
require_once __DIR__.'/core.php';
require_once __DIR__.'/push.php';
function eventTypeAllowed(mixed $type): bool {
    return is_string($type) && (
        in_array($type,['ANOMALIA','NORMAL','ERROR_SENSOR','SIN_ENLACE','REINICIO','CALIBRANDO','PERFIL_NO_VALIDO',
            'RECEPTOR_DESCONECTADO','RECEPTOR_RECONECTADO','EMISOR_DESCONECTADO','EMISOR_RECONECTADO',
            'ERROR_COMUNICACION','SENSOR_CAIDO','SENSOR_RECUPERADO','DESCONOCIDO'],true)
        || preg_match('/^FUTURO_[A-Z][A-Z0-9_]{0,31}$/D',$type)===1
    );
}
function detectionStateAllowed(mixed $state): bool {
    return is_string($state) && (
        in_array($state,['NORMAL','ALERTA','REFERENCIA','ERROR_SENSOR','SIN_ENLACE','DESCONOCIDO'],true)
        || preg_match('/^FUTURO_[A-Z][A-Z0-9_]{0,31}$/D',$state)===1
    );
}
function validateLocation(mixed $loc): void {
    if($loc===null) return;
    if(!is_array($loc)||array_is_list($loc)) fail(400,'INVALID_LOCATION','Ubicación inválida.');
    noExtra($loc,['latitude','longitude','radiusM','source','physicalInstallationVerified']);
    foreach(['latitude'=>90,'longitude'=>180] as $key=>$max) if(!isset($loc[$key])||!is_numeric($loc[$key])||!is_finite((float)$loc[$key])||abs((float)$loc[$key])>$max) fail(400,'INVALID_LOCATION','Coordenadas inválidas.');
    if(array_key_exists('radiusM',$loc)&&$loc['radiusM']!==null&&(!is_numeric($loc['radiusM'])||!is_finite((float)$loc['radiusM'])||(float)$loc['radiusM']<=0||(float)$loc['radiusM']>1000000)) fail(400,'INVALID_LOCATION','Radio de referencia inválido.');
    textField($loc['source']??null);
    if(!is_bool($loc['physicalInstallationVerified']??null)) fail(400,'INVALID_LOCATION','Verificación de ubicación requerida.');
}
function recordCommEvent(array $gw,string $nodeId,int $sequence,string $type,string $message,?string $detail=null): void {
    // Evento sintético de comunicación (receptor/emisor/sensor). Se guarda en el
    // historial igual que los eventos del firmware y se publica por la API pública.
    if(!preg_match('/^[A-Z_]{3,40}$/D',$type)) return;
    $node=query('SELECT id FROM nodes WHERE gateway_id=? AND public_id=?',[$gw['id'],$nodeId])->fetch();
    if(!$node) return;
    $id='COMM:'.$type.':'.bin2hex(random_bytes(8));
    $payload=['id'=>$id,'nodeId'=>$nodeId,'nodeBootId'=>'comm','sequence'=>max(0,$sequence),
        'type'=>$type,'origin'=>$gw['origin'],'drill'=>false,'receivedAtGatewayUptimeMs'=>0,
        'freshness'=>'CURRENT','locationSnapshot'=>null,'profileId'=>null,'syntheticCommunication'=>true,
        'timeSource'=>'UNSYNCED','utc'=>null,'message'=>$message,'detail'=>$detail];
    query('INSERT INTO events(gateway_id,node_id,node_boot_id,event_id,sequence,type,origin,drill,payload,content_hash) VALUES (?,?,?,?,?,?,?,?,?,?) ON DUPLICATE KEY UPDATE id=LAST_INSERT_ID(id)',
        [$gw['id'],$node['id'],'comm',$id,max(0,$sequence),$type,$gw['origin'],0,json_encode($payload,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES),contentHash($payload)]);
}
function handleInternal(string $path,string $method): never {
    if($method!=='POST') fail(404,'NOT_FOUND','Ruta no disponible.');
    $headers=function_exists('getallheaders')?array_change_key_case(getallheaders()):[];
    $token=$_SERVER['HTTP_AUTHORIZATION']??($headers['authorization']??'');
    if(!preg_match('/^Bearer ([a-f0-9]{64})$/D',$token,$m)) fail(401,'DEVICE_REQUIRED','Identidad de dispositivo requerida.');
    $gw=query('SELECT * FROM gateways WHERE token_hash=? AND active=1',[hash('sha256',$m[1])])->fetch();
    if(!$gw) fail(403,'DEVICE_FORBIDDEN','Dispositivo no autorizado.');
    if($gw['origin']==='SIMULATED' && !in_array(appSetting('DEMO_ENABLED','false'),[true,'true',1,'1'],true)) fail(403,'DEMO_DISABLED','La ingesta simulada está desactivada.');
    $b=body();
    if($path==='/internal/v1/authorize') {
        noExtra($b,['session','operation','sectorId']);
        if(!is_string($b['session']??null)||!preg_match('/^[a-f0-9]{64}$/D',$b['session'])) fail(401,'SESSION_REQUIRED','Sesión requerida.');
        if(($b['sectorId']??null)!==$gw['sector_id']) fail(403,'SECTOR_FORBIDDEN','Sector fuera de alcance.');
        if(!in_array($b['operation']??null,['state','diagnostics'],true)) fail(403,'CAPABILITY_UNAVAILABLE','Operación no autorizada.');
        $u=query('SELECT u.id,u.role FROM sessions s JOIN users u ON u.id=s.user_id JOIN user_sector_access a ON a.user_id=u.id WHERE s.token_hash=? AND s.expires_at>UTC_TIMESTAMP(3) AND s.auth_version=u.auth_version AND u.active=1 AND a.sector_id=?',[hash('sha256',$b['session']),$gw['sector_id']])->fetch();
        if(!$u||($b['operation']==='diagnostics'&&$u['role']!=='ADMINISTRADOR')) fail(403,'FORBIDDEN','Operación no autorizada.');
        reply(['authorized'=>true,'userId'=>(string)$u['id'],'operation'=>$b['operation'],'sectorId'=>$gw['sector_id'],'cacheable'=>false]);
    }
    if($path==='/internal/v1/ingest/serial-status') {
        noExtra($b,['status','port','source','detail']);
        $allowedStatus=['SIN DISPOSITIVO','CONECTADO','RECIBIENDO TELEMETRÍA','SIN DATOS','ERROR DE COMUNICACIÓN'];
        $status=$b['status']??null;
        if(!is_string($status)||!in_array($status,$allowedStatus,true)) fail(400,'INVALID_STATUS','Estado de conexión serial inválido.');
        $source=$b['source']??'SERIAL';
        if(!in_array($source,['SERIAL','HTTP'],true)) fail(400,'INVALID_SOURCE','Fuente de telemetría inválida.');
        $port=$b['port']??null;
        if($port!==null&&(!is_string($port)||strlen($port)>40)) fail(400,'INVALID_PORT','Puerto serial inválido.');
        $detail=preg_replace('/[\x00-\x1f]+/',' ',(string)($b['detail']??''));
        $detail=substr($detail===null?'':$detail,0,255);
        $previous=query('SELECT status FROM gateway_status WHERE gateway_id=?',[$gw['id']])->fetch();
        query('INSERT INTO gateway_status(gateway_id,status,port,source,detail,updated_at) VALUES (?,?,?,?,?,UTC_TIMESTAMP(3)) ON DUPLICATE KEY UPDATE status=VALUES(status),port=VALUES(port),source=VALUES(source),detail=VALUES(detail),updated_at=UTC_TIMESTAMP(3)',[$gw['id'],$status,$port,$source,$detail]);
        // Transiciones del enlace con el receptor: se registran en el historial
        // para que queden como evidencia aunque la pestaña estuviera cerrada.
        if($previous && $previous['status']!==$status) {
            $node=query('SELECT public_id FROM nodes WHERE gateway_id=? ORDER BY id LIMIT 1',[$gw['id']])->fetch();
            if($node) {
                $bad=['SIN DISPOSITIVO','SIN DATOS','ERROR DE COMUNICACIÓN'];
                if($status==='ERROR DE COMUNICACIÓN') recordCommEvent($gw,$node['public_id'],0,'ERROR_COMUNICACION','Error de comunicación con el receptor.','El enlace serial reporta errores; requiere revisión.');
                elseif(in_array($status,$bad,true)) recordCommEvent($gw,$node['public_id'],0,'RECEPTOR_DESCONECTADO','Receptor desconectado, requiere revisión.','Estado del enlace: '.$status.'.');
                elseif(in_array($previous['status'],$bad,true)) recordCommEvent($gw,$node['public_id'],0,'RECEPTOR_RECONECTADO','Receptor reconectado.','La telemetría del receptor volvió a recibirse.');
            }
        }
        reply(['stored'=>true,'status'=>$status]);
    }
    if(!in_array($path,['/internal/v1/ingest/events','/internal/v1/ingest/summaries'],true)) fail(404,'NOT_FOUND','Ruta no disponible.');
    noExtra($b,['schemaVersion','items']);
    if(($b['schemaVersion']??null)!==1||!is_array($b['items']??null)||!array_is_list($b['items'])||count($b['items'])<1||count($b['items'])>20) fail(400,'INVALID_BATCH','Lote inválido (máximo 20 registros).');
    $isEvent=str_ends_with($path,'/events');
    $ack=transaction(function()use($b,$gw,$isEvent){
        $acks=[];
        $summaryTransitionKey=null;
        foreach($b['items'] as $e) {
            if(!is_array($e)||array_is_list($e)) fail(400,'INVALID_ITEM','Registro inválido.');
            $node=identifier($e['nodeId']??null); $boot=identifier($e['nodeBootId']??null); $seq=integer($e['sequence']??null);
            if(($e['origin']??null)!==$gw['origin']) fail(403,'ORIGIN_MISMATCH','Origen de datos no autorizado.');
            if(!is_bool($e['drill']??null)) fail(400,'INVALID_DRILL','Bandera de simulacro requerida.');
            integer($e['receivedAtGatewayUptimeMs']??null);
            $nodeRow=query('SELECT id FROM nodes WHERE gateway_id=? AND public_id=?',[$gw['id'],$node])->fetch();
            if(!$nodeRow) fail(403,'NODE_FORBIDDEN','Nodo no aprovisionado.');
            if($isEvent) {
                noExtra($e,['id','nodeId','nodeBootId','sequence','type','origin','drill','receivedAtGatewayUptimeMs','freshness','locationSnapshot','profileId','ack','timeSource','utc']);
                $eventId=identifier($e['id']??null);
                if(!eventTypeAllowed($e['type']??null)) fail(400,'INVALID_TYPE','Tipo de evento inválido.');
                if(!in_array($e['freshness']??null,['CURRENT','HISTORICAL','UNKNOWN'],true)) fail(400,'INVALID_FRESHNESS','Vigencia inválida.');
                if(($e['timeSource']??null)!=='UNSYNCED'||($e['utc']??null)!==null) fail(400,'TIME_NOT_SUPPORTED','Contrato inicial: tiempo monotónico sin UTC de medición.');
                if(($e['profileId']??null)!==null) identifier($e['profileId']);
                if(isset($e['ack'])&&!is_bool($e['ack'])) fail(400,'INVALID_ACK','Confirmación inválida.');
                validateLocation($e['locationSnapshot']??null);
                $hash=contentHash($e);
                query('INSERT INTO events(gateway_id,node_id,node_boot_id,event_id,sequence,type,origin,drill,payload,content_hash) VALUES (?,?,?,?,?,?,?,?,?,?) ON DUPLICATE KEY UPDATE id=LAST_INSERT_ID(id)',[$gw['id'],$nodeRow['id'],$boot,$eventId,$seq,$e['type'],$e['origin'],(int)$e['drill'],json_encode($e,JSON_THROW_ON_ERROR),$hash]);
                $row=query('SELECT id,content_hash FROM events WHERE gateway_id=? AND node_id=? AND node_boot_id=? AND event_id=?',[$gw['id'],$nodeRow['id'],$boot,$eventId])->fetch();
                if(!hash_equals($row['content_hash'],$hash)) fail(409,'IDENTITY_CONFLICT','Identidad repetida con contenido diferente.');
                $acks[]=['id'=>$eventId,'nodeId'=>$node,'nodeBootId'=>$boot,'storageId'=>(string)$row['id']];
                recordPublicStatusTransition('EVENT:'.$gw['id'].':'.$eventId,'EVENT');
            } else {
                noExtra($e,['nodeId','nodeBootId','sequence','origin','drill','receivedAtGatewayUptimeMs','valid','accelerationG','emitterUptimeMs','ageAtObservationMs','detectionState','link','sensorOK','referenceReady','changeG','gyroscopeDps','rssiDbm','eventNumber','confirmedEventNumber','noAck','locationSnapshot']);
                if(!is_bool($e['valid']??null)) fail(400,'INVALID_MEASUREMENT','Validez requerida.');
                if($e['valid']) {
                    $axes=$e['accelerationG']??null; if(!is_array($axes)||array_is_list($axes)) fail(400,'INVALID_MEASUREMENT','Ejes requeridos.');
                    noExtra($axes,['x','y','z']);
                    foreach(['x','y','z'] as $a) if(!isset($axes[$a])||(!is_float($axes[$a])&&!is_int($axes[$a]))||!is_finite((float)$axes[$a])||abs($axes[$a])>16) fail(400,'INVALID_MEASUREMENT','Ejes fuera de rango (g).');
                } elseif(($e['accelerationG']??null)!==null) fail(400,'INVALID_MEASUREMENT','Ejes inválidos deben ser null.');
                foreach(['link','sensorOK','referenceReady','noAck'] as $field) if(array_key_exists($field,$e)&&!is_bool($e[$field])) fail(400,'INVALID_MEASUREMENT','Indicador '.$field.' inválido.');
                if(isset($e['detectionState'])&&!detectionStateAllowed($e['detectionState'])) fail(400,'INVALID_MEASUREMENT','Estado de detección inválido.');
                foreach(['emitterUptimeMs','ageAtObservationMs','eventNumber','confirmedEventNumber'] as $field) if(array_key_exists($field,$e)) integer($e[$field]);
                if(array_key_exists('changeG',$e)&&(!is_numeric($e['changeG'])||!is_finite((float)$e['changeG'])||(float)$e['changeG']<0||(float)$e['changeG']>8)) fail(400,'INVALID_MEASUREMENT','Cambio de aceleración inválido.');
                if(array_key_exists('gyroscopeDps',$e)) {
                    $gyro=$e['gyroscopeDps'];
                    if(!is_array($gyro)||array_is_list($gyro)) fail(400,'INVALID_MEASUREMENT','Giroscopio inválido.');
                    noExtra($gyro,['x','y','z']);
                    foreach(['x','y','z'] as $axis) if(!array_key_exists($axis,$gyro)||($gyro[$axis]!==null&&(!is_numeric($gyro[$axis])||!is_finite((float)$gyro[$axis])||abs((float)$gyro[$axis])>251))) fail(400,'INVALID_MEASUREMENT','Giroscopio fuera de rango.');
                }
                $rssi=$e['rssiDbm']??null;
                if($rssi!==null&&(!is_int($rssi)||$rssi < -127||$rssi>0)) fail(400,'INVALID_MEASUREMENT','RSSI inválido.');
                validateLocation($e['locationSnapshot']??null);
                $hash=contentHash($e);
                $previousTelemetry=query('SELECT payload FROM telemetry_summaries WHERE node_id=? ORDER BY id DESC LIMIT 1',[$nodeRow['id']])->fetch();
                query('INSERT INTO telemetry_summaries(node_id,node_boot_id,sequence,payload,content_hash) VALUES (?,?,?,?,?) ON DUPLICATE KEY UPDATE id=LAST_INSERT_ID(id)',[$nodeRow['id'],$boot,$seq,json_encode($e,JSON_THROW_ON_ERROR),$hash]);
                $row=query('SELECT content_hash FROM telemetry_summaries WHERE node_id=? AND node_boot_id=? AND sequence=?',[$nodeRow['id'],$boot,$seq])->fetch();
                if(!hash_equals($row['content_hash'],$hash)) fail(409,'IDENTITY_CONFLICT','Identidad repetida con contenido diferente.');
                // Transiciones de enlace emisor/receptor y del sensor, persistidas en el historial.
                $previousPayload=json_decode($previousTelemetry['payload']??'null',true);
                if(is_array($previousPayload)) {
                    $nowLink=$e['link']??null; $wasLink=$previousPayload['link']??null;
                    if(is_bool($nowLink)&&is_bool($wasLink)&&$nowLink!==$wasLink) {
                        if($nowLink) recordCommEvent($gw,$node,$seq,'EMISOR_RECONECTADO','Emisor reconectado.','El receptor vuelve a recibir telemetría del emisor.');
                        else recordCommEvent($gw,$node,$seq,'EMISOR_DESCONECTADO','Emisor desconectado, requiere revisión.','El receptor no recibe datos del emisor.');
                    }
                    $nowSensor=$e['sensorOK']??null; $wasSensor=$previousPayload['sensorOK']??null;
                    if(is_bool($nowSensor)&&is_bool($wasSensor)&&$nowSensor!==$wasSensor) {
                        if($nowSensor) recordCommEvent($gw,$node,$seq,'SENSOR_RECUPERADO','Sensor recuperado.','El MPU6050 vuelve a reportar lecturas válidas.');
                        else recordCommEvent($gw,$node,$seq,'SENSOR_CAIDO','Sensor con fallo, requiere revisión.','El MPU6050 reporta error de lectura.');
                    }
                }
                $acks[]=['nodeId'=>$node,'nodeBootId'=>$boot,'sequence'=>$seq];
                $summaryTransitionKey='SUMMARY:'.$gw['id'].':'.$node.':'.$boot.':'.$seq;
            }
        }
        // Una sola comprobación de transición por lote: llamarla por muestra
        // multiplicaba por 20 el coste de publicStatus() sin aportar nada.
        if($summaryTransitionKey!==null) recordPublicStatusTransition($summaryTransitionKey,'SUMMARY');
        if($isEvent) audit(null,$gw['sector_id'],'INGEST_EVENTS',$gw['id']);
        return $acks;
    });
    reply(['committed'=>true,'acknowledgements'=>$ack,'ackType'=>'MYSQL_COMMIT']);
}
