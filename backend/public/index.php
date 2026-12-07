<?php
declare(strict_types=1);
require __DIR__.'/../src/core.php';
require __DIR__.'/../src/push.php';
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');
function requireCurrentAnomaly(string $sectorId,string $nodeId,string $eventStorageId,string $eventId): void {
    if(!preg_match('/^\d{1,20}$/D',$eventStorageId)) fail(400,'INVALID_TRIGGER','Identidad del evento inválida.');
    $eventRow=query("SELECT e.id,e.node_id,e.node_boot_id,e.payload
        FROM events e JOIN gateways g ON g.id=e.gateway_id JOIN nodes n ON n.id=e.node_id
        WHERE e.id=? AND e.event_id=? AND n.public_id=? AND g.sector_id=? AND g.active=1
          AND g.origin='REAL' AND e.origin='REAL' AND e.drill=0 AND e.type='ANOMALIA' LIMIT 1 FOR UPDATE",
        [$eventStorageId,$eventId,$nodeId,$sectorId])->fetch();
    if(!$eventRow) fail(409,'ANOMALY_NOT_CURRENT','El evento ya no está disponible para activación automática.');
    $event=json_decode($eventRow['payload'],true);
    if(!is_array($event)||($event['freshness']??null)!=='CURRENT') fail(409,'ANOMALY_NOT_CURRENT','El evento no tiene vigencia actual.');
    $latestEvent=query("SELECT id FROM events WHERE node_id=? AND origin='REAL' AND drill=0
        AND COALESCE(JSON_UNQUOTE(JSON_EXTRACT(payload,'$.syntheticCommunication')),'false')<>'true'
        ORDER BY id DESC LIMIT 1 FOR UPDATE",[$eventRow['node_id']])->fetch();
    if(!$latestEvent||(string)$latestEvent['id']!==(string)$eventRow['id']) fail(409,'ANOMALY_NOT_CURRENT','Existe un evento de detección más reciente.');
    $latestCommunication=query("SELECT type FROM events WHERE node_id=? AND origin='REAL' AND drill=0
        AND JSON_UNQUOTE(JSON_EXTRACT(payload,'$.syntheticCommunication'))='true'
        AND type IN ('RECEPTOR_DESCONECTADO','RECEPTOR_RECONECTADO','EMISOR_DESCONECTADO','EMISOR_RECONECTADO',
            'ERROR_COMUNICACION','SENSOR_CAIDO','SENSOR_RECUPERADO')
        ORDER BY id DESC LIMIT 1 FOR UPDATE",[$eventRow['node_id']])->fetch();
    if($latestCommunication&&in_array($latestCommunication['type'],['RECEPTOR_DESCONECTADO','EMISOR_DESCONECTADO','ERROR_COMUNICACION','SENSOR_CAIDO'],true)) {
        fail(409,'ANOMALY_NOT_CURRENT','El último estado de comunicación o sensor no permite activar.');
    }
    $summary=query("SELECT ts.node_boot_id,ts.payload,
        GREATEST(0,TIMESTAMPDIFF(MICROSECOND,ts.ingested_at,UTC_TIMESTAMP(3))/1000) AS age_ms
        FROM telemetry_summaries ts WHERE ts.node_id=? ORDER BY ts.id DESC LIMIT 1 FOR UPDATE",[$eventRow['node_id']])->fetch();
    $data=is_array($summary)?json_decode($summary['payload'],true):null;
    if(!is_array($data)||(string)$summary['node_boot_id']!==(string)$eventRow['node_boot_id']
        ||(int)$summary['age_ms']>=2500||($data['detectionState']??null)!=='ALERTA'
        ||($data['link']??null)!==true||($data['sensorOK']??null)!==true) {
        fail(409,'ANOMALY_NOT_CURRENT','La anomalía ya no está vigente o el enlace/sensor no está disponible.');
    }
}
try {
    $path=isset($_SERVER['PATH_INFO']) && (str_starts_with($_SERVER['PATH_INFO'],'/api/') || str_starts_with($_SERVER['PATH_INFO'],'/internal/')) ? $_SERVER['PATH_INFO'] : parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH);
    $method=$_SERVER['REQUEST_METHOD'];
    $origin=(string)appSetting('APP_ORIGIN','https://localhost:8443');
    $allowedOrigins=[$origin];
    foreach(explode(',',(string)appSetting('APP_ORIGIN_ALT','')) as $altOrigin){ $altOrigin=trim($altOrigin); if($altOrigin!=='') $allowedOrigins[]=$altOrigin; }
    $expected=parse_url($origin,PHP_URL_HOST).(parse_url($origin,PHP_URL_PORT)?':'.parse_url($origin,PHP_URL_PORT):'');
    if(($_SERVER['HTTP_HOST']??'')!==$expected) fail(403,'HOST_REJECTED','Host no permitido.');
    if(parse_url($origin,PHP_URL_SCHEME)!=='https') {
        $localHost=in_array(strtolower(parse_url($origin,PHP_URL_HOST)??''),['localhost','127.0.0.1'],true);
        $localClient=in_array($_SERVER['REMOTE_ADDR']??'', ['127.0.0.1','::1'],true);
        if(!$localHost||!$localClient) fail(403,'HTTPS_REQUIRED','HTTP solo está permitido en localhost.');
    } elseif(($_SERVER['HTTPS']??'')!=='on') fail(403,'HTTPS_REQUIRED','Se requiere HTTPS.');
    $mutation=!in_array($method,['GET','HEAD'],true);
    $internal=str_starts_with($path,'/internal/');
    if($mutation && !$internal && !in_array($_SERVER['HTTP_ORIGIN']??'', $allowedOrigins, true)) fail(403,'ORIGIN_REJECTED','Origen no permitido.');
    if($path==='/api/v1/public/state' && $method==='GET') reply(publicState());
    if($path==='/api/public/status' && $method==='GET') reply(publicStatus());
    if($path==='/api/public/push/token' && $method==='POST') pushRegisterEndpoint();
    if($path==='/api/public/push/token/revoke' && $method==='POST') pushRevokeEndpoint();
    if($path==='/api/public/push/test' && $method==='POST') pushTestEndpoint();
    if($path==='/api/estado') fail(501,'LEGACY_UNAVAILABLE','Adaptador pendiente del JSON real del receptor.');
    if($path==='/api/v1/session' && $method==='POST') {
        $b=body(); noExtra($b,['username','password']); $name=textField($b['username']??null,80); $pass=textField($b['password']??null,128);
        $bucket=hash('sha256',$_SERVER['REMOTE_ADDR']??'local');
        $allowed=transaction(function()use($bucket){
            query('INSERT IGNORE INTO login_attempts VALUES (?,0,DATE_ADD(UTC_TIMESTAMP(3),INTERVAL 5 MINUTE))',[$bucket]);
            $r=query('SELECT attempts,expires_at<=UTC_TIMESTAMP(3) AS expired FROM login_attempts WHERE bucket=? FOR UPDATE',[$bucket])->fetch();
            if($r['expired']) query('UPDATE login_attempts SET attempts=0,expires_at=DATE_ADD(UTC_TIMESTAMP(3),INTERVAL 5 MINUTE) WHERE bucket=?',[$bucket]);
            elseif($r['attempts']>=10) return false;
            query('UPDATE login_attempts SET attempts=attempts+1 WHERE bucket=?',[$bucket]); return true;
        });
        if(!$allowed) fail(429,'RATE_LIMIT','Demasiados intentos. Espere cinco minutos.');
        $u=query('SELECT * FROM users WHERE username=?',[$name])->fetch();
        // Fixed dummy Argon2 hash preserves password work for unknown accounts.
        $dummy='$argon2id$v=19$m=65536,t=3,p=1$MDEyMzQ1Njc4OWFiY2RlZg$UPoZhUNwEOnHbueN8iCT0OXVCXFOcBNVCpMFdD3F2zA';
        $valid=password_verify($pass,$u?$u['password_hash']:$dummy);
        if(!$valid||!$u||!$u['active']) fail(401,'INVALID_CREDENTIALS','Identificación o contraseña incorrectas.');
        $token=bin2hex(random_bytes(32));
        transaction(function()use($u,$token){
            query('INSERT INTO sessions VALUES (?,?,?,DATE_ADD(UTC_TIMESTAMP(3),INTERVAL 8 HOUR))',[hash('sha256',$token),$u['id'],$u['auth_version']]);
            query('UPDATE users SET last_login_at=UTC_TIMESTAMP(3) WHERE id=?',[$u['id']]);
            foreach(scopes((string)$u['id']) as $s) audit((string)$u['id'],$s,'LOGIN',(string)$u['id']);
        });
        cookie($token,time()+28800); reply(['csrfToken'=>csrfToken($token),'user'=>['id'=>(string)$u['id'],'username'=>$u['username'],'role'=>$u['role'],'sectors'=>scopes((string)$u['id'])]]);
    }
    if($internal) { require __DIR__.'/../src/ingest.php'; handleInternal($path,$method); }
    $admin=in_array($path,['/api/v1/info','/api/v1/events','/api/v1/incidents','/api/v1/config','/api/v1/node-locations','/api/v1/users','/api/v1/audit','/api/v1/manual-alert'],true)||str_starts_with($path,'/api/v1/users/')||str_starts_with($path,'/api/v1/incidents/')||str_starts_with($path,'/api/v1/export/')||str_starts_with($path,'/api/v1/commands');
    $u=sessionUser($admin,$mutation);
    if($path==='/api/v1/me' && $method==='GET') reply(['user'=>$u,'csrfToken'=>csrfToken(sessionToken())]);
    if($path==='/api/v1/session' && $method==='DELETE') {
        query('DELETE FROM sessions WHERE token_hash=?',[hash('sha256',sessionToken())]); cookie('',time()-3600); reply(['ok'=>true]);
    }
    if($path==='/api/v1/me/password' && $method==='POST') {
        $b=body(); $pass=passwordValue($b['password']??null); $old=textField($b['currentPassword']??null,128);
        transaction(function()use($u,$pass,$old){
            $record=query('SELECT password_hash FROM users WHERE id=? FOR UPDATE',[$u['id']])->fetch();
            if(!password_verify($old,$record['password_hash'])) fail(403,'INVALID_PASSWORD','Contraseña actual incorrecta.');
            query('UPDATE users SET password_hash=?, auth_version=auth_version+1 WHERE id=?',[hashPassword($pass),$u['id']]);
            query('DELETE FROM sessions WHERE user_id=?',[$u['id']]); foreach($u['sectors'] as $s) audit($u['id'],$s,'PASSWORD_CHANGE',$u['id']);
        }); cookie('',time()-3600); reply(['ok'=>true,'sessionRevoked'=>true]);
    }
    if($path==='/api/v1/state' && $method==='GET') {
        $state=publicState($u['sectors']); $state['authorizedSectors']=$u['sectors'];
        foreach($u['sectors'] as $s) {
            $row=query('SELECT payload FROM config_versions WHERE sector_id=? ORDER BY version DESC LIMIT 1',[$s])->fetch();
            if($row) $state['notices'][]=['sectorId'=>$s,'text'=>json_decode($row['payload'],true)['notice']];
        }
        reply($state);
    }
    if($path==='/api/v1/telemetry' && $method==='GET') {
        // Ventana de alta frecuencia para la gráfica: devuelve todas las muestras
        // persistidas (hasta 4 Hz) en lugar de solo la última lectura.
        $after=$_GET['after']??'';
        if(!is_string($after)||($after!==''&&!preg_match('/^\d{1,20}$/D',$after))) fail(400,'INVALID_CURSOR','Cursor inválido.');
        $initial=$after==='';
        $items=[];
        if(count($u['sectors'])===0) reply(['items'=>[],'initial'=>$initial,'nextCursor'=>$after,'windowMs'=>60000,'maxPoints'=>240]);
        $marks=implode(',',array_fill(0,count($u['sectors']),'?'));
        $base="FROM telemetry_summaries ts JOIN nodes n ON n.id=ts.node_id JOIN gateways g ON g.id=n.gateway_id
               WHERE g.active=1 AND g.origin='REAL' AND g.sector_id IN ($marks)
               AND ts.ingested_at>=DATE_SUB(UTC_TIMESTAMP(3),INTERVAL 65 SECOND)";
        $params=array_values($u['sectors']);
        if($initial) {
            $rows=query("SELECT ts.id,ts.sequence,ts.ingested_at,n.public_id,ts.payload $base ORDER BY ts.id DESC LIMIT 240",$params)->fetchAll();
            $rows=array_reverse($rows);
        } else {
            $params[]=(int)$after;
            $rows=query("SELECT ts.id,ts.sequence,ts.ingested_at,n.public_id,ts.payload $base AND ts.id>? ORDER BY ts.id ASC LIMIT 300",$params)->fetchAll();
        }
        foreach($rows as $r) {
            $p=json_decode($r['payload'],true);
            if(!is_array($p)) continue;
            $axes=is_array($p['accelerationG']??null)?$p['accelerationG']:null;
            $items[]=[
                'id'=>(string)$r['id'],
                'nodeId'=>(string)$r['public_id'],
                'sequence'=>(int)$r['sequence'],
                'ingestedAt'=>str_replace(' ','T',$r['ingested_at']).'Z',
                'valid'=>($p['valid']??false)===true,
                'axes'=>$axes,
                'change'=>is_numeric($p['changeG']??null)?(float)$p['changeG']:null,
                'detectionState'=>$p['detectionState']??null,
                'link'=>($p['link']??false)===true,
                'sensorOK'=>($p['sensorOK']??false)===true,
            ];
        }
        $lastId=$items?$items[count($items)-1]['id']:($initial?'0':$after);
        reply(['items'=>$items,'initial'=>$initial,'nextCursor'=>$lastId,'windowMs'=>60000,'maxPoints'=>240]);
    }
    if($path==='/api/v1/info' && $method==='GET') reply(['apiVersion'=>1,'receiverIntegrated'=>true,'firmwareVersion'=>'SismoAlert Integral V3','capabilities'=>['hardwareCommands'=>false,'windowMetrics'=>false,'legacyAdapter'=>false,'telemetryIngestion'=>true,'espNowV3'=>true],'limits'=>['eventPage'=>50,'batch'=>20,'bodyBytes'=>65536,'chartPoints'=>240],'sectors'=>$u['sectors']]);
    if($path==='/api/v1/users' && $method==='GET') {
        $rows=query('SELECT u.id,u.username,u.role,u.active,u.last_login_at,
                (SELECT COUNT(*) FROM sessions s WHERE s.user_id=u.id AND s.auth_version=u.auth_version AND s.expires_at>UTC_TIMESTAMP(3)) AS active_sessions
            FROM users u ORDER BY u.id LIMIT 501')->fetchAll();
        $rows=array_values(array_filter(array_map(function($r){
            $r['id']=(string)$r['id'];$r['active']=(bool)$r['active'];$r['active_sessions']=(int)$r['active_sessions'];
            $r['last_login_at']=$r['last_login_at']?str_replace(' ','T',$r['last_login_at']).'Z':null;
            $r['sectors']=scopes($r['id']);return $r;
        },$rows),fn($r)=>count($r['sectors'])>0&&!array_diff($r['sectors'],$u['sectors'])));
        reply(['users'=>array_slice($rows,0,500),'limit'=>500]);
    }
    if($path==='/api/v1/users' && $method==='POST') {
        $b=body(); noExtra($b,['username','password','role','sectors']); $name=textField($b['username']??null,80); $pw=passwordValue($b['password']??null); $role=roleValue($b['role']??null); $ss=scopeList($u,$b['sectors']??null);
        $id=transaction(function()use($name,$pw,$role,$ss,$u){
            query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
            $u=sessionUser(true,true); foreach($ss as $s) sector($u,$s);
            if((int)query('SELECT COUNT(*) FROM users')->fetchColumn()>=500) fail(409,'USER_LIMIT','Límite inicial: 500 cuentas.');
            if(query('SELECT id FROM users WHERE username=?',[$name])->fetch()) fail(409,'USERNAME_EXISTS','La cuenta ya existe.');
            query('INSERT INTO users(username,password_hash,role) VALUES (?,?,?)',[$name,hashPassword($pw),$role]); $id=db()->lastInsertId();
            foreach($ss as $s) { query('INSERT INTO user_sector_access VALUES (?,?)',[$id,$s]); audit($u['id'],$s,'USER_CREATE',$id); } return $id;
        }); reply(['id'=>$id],201);
    }
    if(preg_match('#^/api/v1/users/([1-9][0-9]*)$#D',$path,$match) && $method==='PATCH') {
        $id=$match[1]; $b=body(); noExtra($b,['role','active','sectors']);
        transaction(function()use($id,$b,$u){
            query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
            // Recheck permissions after taking the lock to prevent concurrent privilege changes.
            $u=sessionUser(true,true);
            $target=query('SELECT id,role,active FROM users WHERE id=? FOR UPDATE',[$id])->fetch();
            if(!$target) fail(404,'NOT_FOUND','Cuenta no encontrada.');
            $old=scopes($id); if(!$old||array_diff($old,$u['sectors'])) fail(403,'SECTOR_FORBIDDEN','Cuenta fuera de su alcance.');
            $ss=array_key_exists('sectors',$b)?scopeList($u,$b['sectors']):$old;
            $role=array_key_exists('role',$b)?roleValue($b['role']):$target['role'];
            $active=$b['active']??(bool)$target['active']; if(!is_bool($active)) fail(400,'INVALID_ACTIVE','Estado inválido.');
            $count=(int)query("SELECT COUNT(*) FROM users WHERE role='ADMINISTRADOR' AND active=1")->fetchColumn();
            if($target['role']==='ADMINISTRADOR' && $target['active'] && (!$active||$role!=='ADMINISTRADOR') && $count<=1) fail(409,'LAST_ADMIN','No se puede desactivar o degradar al último administrador.');
            query('UPDATE users SET role=?,active=?,auth_version=auth_version+1 WHERE id=?',[$role,(int)$active,$id]); query('DELETE FROM sessions WHERE user_id=?',[$id]);
            query('DELETE FROM user_sector_access WHERE user_id=?',[$id]); foreach($ss as $s) query('INSERT INTO user_sector_access VALUES (?,?)',[$id,$s]);
            foreach(array_unique([...$old,...$ss]) as $s) audit($u['id'],$s,'USER_UPDATE',$id);
        }); reply(['ok'=>true,'sessionsRevoked'=>true]);
    }
    if(preg_match('#^/api/v1/users/([1-9][0-9]*)/sessions$#D',$path,$match) && $method==='DELETE') {
        $id=$match[1];
        $revoked=transaction(function()use($id){
            query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
            $actor=sessionUser(true,true);
            $target=query('SELECT id FROM users WHERE id=? FOR UPDATE',[$id])->fetch();
            if(!$target) fail(404,'NOT_FOUND','Cuenta no encontrada.');
            $targetSectors=scopes($id);
            if(!$targetSectors||array_diff($targetSectors,$actor['sectors'])) fail(403,'SECTOR_FORBIDDEN','Cuenta fuera de su alcance.');
            $count=query('SELECT COUNT(*) FROM sessions WHERE user_id=? AND expires_at>UTC_TIMESTAMP(3)',[$id])->fetchColumn();
            query('DELETE FROM sessions WHERE user_id=?',[$id]);
            foreach($targetSectors as $s) audit($actor['id'],$s,'SESSION_REVOKE',$id);
            return (int)$count;
        });
        reply(['ok'=>true,'revoked'=>$revoked,'selfRevoked'=>$id===$u['id']]);
    }
    if($path==='/api/v1/incidents'||str_starts_with($path,'/api/v1/incidents/')) {
        require __DIR__.'/../src/incident_workflow.php';
        handleIncidents($u,$path,$method);
    }
    if($path==='/api/v1/config') {
        $b=$method==='PATCH'?body():[]; $s=sector($u,$b['sectorId']??$_GET['sectorId']??'');
        if($method==='GET') {
            $r=query('SELECT version,payload FROM config_versions WHERE sector_id=? ORDER BY version DESC LIMIT 1',[$s])->fetch();
            reply(['sectorId'=>$s,'version'=>$r?(int)$r['version']:0,'desired'=>$r?json_decode($r['payload'],true):['notice'=>''],'appliedToHardware'=>false,'hardwareWritable'=>false]);
        }
        if($method==='PATCH') {
            noExtra($b,['sectorId','expectedVersion','notice']); $expectedVersion=integer($b['expectedVersion']??null,2147483646);
            $notice=$b['notice']??null; if(!is_string($notice)||strlen($notice)>1000) fail(400,'INVALID_CONFIG','Aviso demasiado largo.');
            $version=transaction(function()use($u,$s,$notice,$expectedVersion){
                query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
                $u=sessionUser(true,true); sector($u,$s);
                query('SELECT id FROM sectors WHERE id=? FOR UPDATE',[$s]);
                $v=(int)(query('SELECT MAX(version) FROM config_versions WHERE sector_id=?',[$s])->fetchColumn()?:0);
                if($v!==$expectedVersion) fail(409,'VERSION_CONFLICT','La configuración cambió. Recargue antes de guardar.');
                query('INSERT INTO config_versions(sector_id,version,payload,actor_id) VALUES (?,?,?,?)',[$s,$v+1,json_encode(['notice'=>$notice]),$u['id']]); audit($u['id'],$s,'CONFIG_UPDATE',(string)($v+1)); return $v+1;
            }); reply(['version'=>$version,'appliedToHardware'=>false]);
        }
    }
    if($path==='/api/v1/audit' && $method==='GET') {
        $s=sector($u,$_GET['sectorId']??'');
        $cursor=$_GET['cursor']??'0';if(!is_string($cursor)||!preg_match('/^\d{1,20}$/D',$cursor))fail(400,'INVALID_CURSOR','Cursor inválido.');
        $limit=filter_var($_GET['limit']??50,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>100]]);
        if($limit===false)fail(400,'INVALID_LIMIT','Límite entre 1 y 100.');
        $filters=['sector_id=?'];$filterArgs=[$s];
        foreach(['from'=>'a.created_at>=?','to'=>'a.created_at<DATE_ADD(?,INTERVAL 1 DAY)'] as $name=>$clause) {
            $date=$_GET[$name]??'';
            if(!is_string($date)||($date!==''&&(!preg_match('/^\d{4}-\d{2}-\d{2}$/D',$date)||!checkdate((int)substr($date,5,2),(int)substr($date,8,2),(int)substr($date,0,4)))))fail(400,'INVALID_DATE','Fecha inválida.');
            if($date!==''){$filters[]=$clause;$filterArgs[]=$name==='from'?$date.' 00:00:00.000':$date.' 00:00:00.000';}
        }
        if(isset($_GET['from'],$_GET['to'])&&$_GET['from']!==''&&$_GET['to']!==''&&$_GET['from']>$_GET['to'])fail(400,'INVALID_DATE_RANGE','La fecha inicial no puede ser posterior a la final.');
        $actorId=$_GET['actorId']??'';
        if($actorId!=='') {
            if(!is_string($actorId)||!preg_match('/^[1-9]\d{0,19}$/D',$actorId))fail(400,'INVALID_ACTOR','Cuenta inválida.');
            $filters[]='a.actor_id=?';$filterArgs[]=$actorId;
        }
        $action=$_GET['action']??'';
        if($action!=='') {
            if(!is_string($action)||!preg_match('/^[A-Z_]{1,64}$/D',$action))fail(400,'INVALID_ACTION','Acción inválida.');
            $filters[]='a.action=?';$filterArgs[]=$action;
        }
        $filterSql=implode(' AND ',$filters);
        $countFilters=array_map(fn($filter)=>str_starts_with($filter,'a.')?substr($filter,2):$filter,$filters);
        $total=(int)query('SELECT COUNT(*) FROM audit_logs WHERE '.implode(' AND ',$countFilters),$filterArgs)->fetchColumn();
        $args=[...$filterArgs,$cursor];
        $rows=query('SELECT a.id,a.actor_id,u.username AS actor_name,a.action,a.resource,a.outcome,a.created_at,a.correlation_id
            FROM audit_logs a LEFT JOIN users u ON u.id=a.actor_id WHERE '.$filterSql.' AND a.id>?
            ORDER BY a.id LIMIT '.($limit+1),$args)->fetchAll();
        $more=count($rows)>$limit;$rows=array_slice($rows,0,$limit);
        foreach($rows as &$r) {
            $r['id']=(string)$r['id'];$r['actor_id']=$r['actor_id']===null?null:(string)$r['actor_id'];
            $r['created_at']=str_replace(' ','T',$r['created_at']).'Z';
        }
        reply(['items'=>$rows,'total'=>$total,'pageSize'=>$limit,'filters'=>['from'=>$_GET['from']??null,'to'=>$_GET['to']??null,'actorId'=>$actorId?:null,'action'=>$action?:null],
            'timeSource'=>'SERVER_UTC','nextCursor'=>$more?(string)end($rows)['id']:null]);
    }
    if(($path==='/api/v1/events'||str_starts_with($path,'/api/v1/export/')) && $method==='GET') { require __DIR__.'/../src/history.php'; history($u,$path); }
    if($path==='/api/v1/manual-alert' && $method==='POST') {
        $b=body(); noExtra($b,['action','sectorId','mode','currentPassword','nodeId','eventStorageId','eventId']);
        $action=$b['action']??null;
        if(!in_array($action,['ACTIVAR','FINALIZAR'],true)) fail(400,'INVALID_ACTION','Acción inválida: use ACTIVAR o FINALIZAR.');
        $s=sector($u,$b['sectorId']??'');
        $on=$action==='ACTIVAR';
        $mode=$b['mode']??'MANUAL';
        if(!in_array($mode,['MANUAL','AUTOMATIC'],true)||($mode==='AUTOMATIC'&&!$on)) fail(400,'INVALID_MODE','Modo de activación inválido.');
        $currentPassword=$b['currentPassword']??null;
        if($mode==='MANUAL'&&(!is_string($currentPassword)||$currentPassword===''||strlen($currentPassword)>128)) fail(400,'REAUTH_REQUIRED','Reingrese su contraseña para confirmar la acción.');
        if($mode==='AUTOMATIC'&&array_key_exists('currentPassword',$b)) fail(400,'INVALID_MODE','La confirmación automática no recibe credenciales.');
        $nodeId=$mode==='AUTOMATIC'?identifier($b['nodeId']??null):null;
        $triggerStorageId=$mode==='AUTOMATIC'?textField($b['eventStorageId']??null,20):null;
        $triggerEventId=$mode==='AUTOMATIC'?identifier($b['eventId']??null):null;
        $result=transaction(function()use($u,$s,$action,$on,$mode,$currentPassword,$nodeId,$triggerStorageId,$triggerEventId){
            query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
            $actor=sessionUser(true,true); sector($actor,$s);
            if($mode==='MANUAL') {
                $record=query('SELECT password_hash FROM users WHERE id=? AND active=1',[$actor['id']])->fetch();
                if(!$record||!password_verify($currentPassword,$record['password_hash'])) fail(403,'INVALID_PASSWORD','Contraseña actual incorrecta.');
            }
            query('SELECT id FROM sectors WHERE id=? FOR UPDATE',[$s]);
            $current=query('SELECT active FROM manual_alerts WHERE sector_id=? FOR UPDATE',[$s])->fetch();
            if($current&&((bool)$current['active'])===$on) return ['eventId'=>null,'unchanged'=>true];
            if($mode==='AUTOMATIC') requireCurrentAnomaly($s,(string)$nodeId,(string)$triggerStorageId,(string)$triggerEventId);
            $gw=query("SELECT id FROM gateways WHERE sector_id=? AND active=1 AND origin='REAL' ORDER BY id LIMIT 1",[$s])->fetch();
            if(!$gw) fail(409,'GATEWAY_UNAVAILABLE','No hay receptor aprovisionado para este sector.');
            $node=query('SELECT id,public_id FROM nodes WHERE gateway_id=? ORDER BY id LIMIT 1',[$gw['id']])->fetch();
            if(!$node) fail(409,'NODE_UNAVAILABLE','No hay nodo aprovisionado para este sector.');
            $seq=(int)query('SELECT COALESCE(MAX(sequence),0) FROM events WHERE node_id=?',[$node['id']])->fetchColumn();
            $id=($mode==='AUTOMATIC'?'AUTO:':'MANUAL:').$s.':'.bin2hex(random_bytes(6));
            $payload=['id'=>$id,'nodeId'=>(string)$node['public_id'],'nodeBootId'=>'manual','sequence'=>$seq+1,
                'type'=>$action==='ACTIVAR'?'ANOMALIA':'NORMAL','origin'=>'REAL','drill'=>false,
                'receivedAtGatewayUptimeMs'=>0,'freshness'=>'CURRENT','locationSnapshot'=>null,'profileId'=>null,
                'timeSource'=>'UNSYNCED','utc'=>null,'manualAction'=>$action,'manualActor'=>(string)$actor['id'],
                'activationMode'=>$mode,'triggerEventId'=>$triggerEventId];
            query('INSERT INTO events(gateway_id,node_id,node_boot_id,event_id,sequence,type,origin,drill,payload,content_hash) VALUES (?,?,?,?,?,?,?,?,?,?) ON DUPLICATE KEY UPDATE id=LAST_INSERT_ID(id)',
                [$gw['id'],$node['id'],'manual',$id,$seq+1,$payload['type'],'REAL',0,json_encode($payload,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES),contentHash($payload)]);
            query('INSERT INTO manual_alerts(sector_id,active,event_id,updated_at) VALUES (?,?,?,UTC_TIMESTAMP(3)) ON DUPLICATE KEY UPDATE active=VALUES(active),event_id=VALUES(event_id),updated_at=UTC_TIMESTAMP(3)',
                [$s,$on?1:0,$id]);
            audit($actor['id'],$s,$mode==='MANUAL'?'MANUAL_ALERT':'AUTOMATIC_ALERT_CONFIRM',$action.':'.$id);
            recordPublicStatusTransition(($mode==='MANUAL'?'MANUAL:':'AUTO:').$id,$mode==='MANUAL'?'MANUAL':'AUTO',$mode==='MANUAL'&&$on);
            return ['eventId'=>$id,'unchanged'=>false];
        });
        reply(['ok'=>true,'active'=>$on,'eventId'=>$result['eventId'],'unchanged'=>$result['unchanged']]);
    }
    if($path==='/api/v1/node-locations' && $method==='GET') {
        $s=sector($u,$_GET['sectorId']??'');
        $rows=query("SELECT n.public_id,g.id AS gateway_id,lv.version,lv.latitude,lv.longitude,lv.radius_m,
                lv.physical_installation_verified
            FROM nodes n JOIN gateways g ON g.id=n.gateway_id
            LEFT JOIN node_location_versions lv ON lv.node_id=n.id
              AND lv.version=(SELECT MAX(lv2.version) FROM node_location_versions lv2 WHERE lv2.node_id=n.id)
            WHERE g.sector_id=? AND g.active=1 AND g.origin='REAL' ORDER BY n.id LIMIT 101",[$s])->fetchAll();
        $nodes=array_map(fn($r)=>[
           'id'=>(string)$r['public_id'],'gatewayId'=>(string)$r['gateway_id'],
            'version'=>$r['version']===null?0:(int)$r['version'],
            'location'=>$r['version']===null?null:[
                'latitude'=>(float)$r['latitude'],'longitude'=>(float)$r['longitude'],
                'radiusM'=>$r['radius_m']===null?null:(float)$r['radius_m'],
                'physicalInstallationVerified'=>(bool)$r['physical_installation_verified'],
                'appliedToHardware'=>false
            ]
        ],array_slice($rows,0,100));
        reply(['sectorId'=>$s,'nodes'=>$nodes,'limit'=>100]);
    }
    if($path==='/api/v1/node-locations' && $method==='PATCH') {
        $b=body(); noExtra($b,['sectorId','gatewayId','nodeId','expectedVersion','latitude','longitude','radiusM','physicalInstallationVerified']);
        $s=sector($u,$b['sectorId']??null); $nodeId=identifier($b['nodeId']??null);
        $gatewayId=identifier($b['gatewayId']??null);
        $expected=integer($b['expectedVersion']??null,2147483646);
        foreach(['latitude'=>90,'longitude'=>180] as $field=>$max) {
            $v=$b[$field]??null;
            if((!is_float($v)&&!is_int($v))||!is_finite((float)$v)||abs((float)$v)>$max) fail(400,'INVALID_LOCATION','Coordenadas inválidas.');
        }
        $radius=$b['radiusM']??null;
        if($radius!==null&&((!is_float($radius)&&!is_int($radius))||!is_finite((float)$radius)||(float)$radius<=0||(float)$radius>1000000)) fail(400,'INVALID_LOCATION','Radio de referencia inválido.');
        $verified=$b['physicalInstallationVerified']??null;
        if(!is_bool($verified)) fail(400,'INVALID_LOCATION','Indique si la ubicación fue verificada físicamente.');
        $version=transaction(function()use($u,$s,$gatewayId,$nodeId,$expected,$b,$radius,$verified){
            query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
            $actor=sessionUser(true,true); sector($actor,$s);
            $node=query("SELECT n.id FROM nodes n JOIN gateways g ON g.id=n.gateway_id
                WHERE g.id=? AND n.public_id=? AND g.sector_id=? AND g.active=1 AND g.origin='REAL' FOR UPDATE",[$gatewayId,$nodeId,$s])->fetch();
            if(!$node) fail(404,'NODE_NOT_FOUND','Nodo REAL no encontrado en el sector autorizado.');
            $current=(int)(query('SELECT COALESCE(MAX(version),0) FROM node_location_versions WHERE node_id=?',[$node['id']])->fetchColumn()?:0);
            if($current!==$expected) fail(409,'VERSION_CONFLICT','La ubicación cambió. Recargue antes de guardar.');
            $next=$current+1;
            query('INSERT INTO node_location_versions(node_id,version,latitude,longitude,radius_m,physical_installation_verified,actor_id)
                VALUES (?,?,?,?,?,?,?)',[$node['id'],$next,$b['latitude'],$b['longitude'],$radius,$verified?1:0,$actor['id']]);
            audit($actor['id'],$s,'NODE_LOCATION_UPDATE',$nodeId.':'.$next);
            return $next;
        });
        reply(['version'=>$version,'appliedToHardware'=>false]);
    }
    if(str_starts_with($path,'/api/v1/commands')) fail(501,'CAPABILITY_UNAVAILABLE','El firmware no anuncia comandos autorizados.');
    fail(404,'NOT_FOUND','Ruta no disponible.');
} catch(ApiError $e) { reply(['error'=>['code'=>$e->errorCode,'message'=>$e->getMessage()]],$e->status); }
catch(PDOException $e) { error_log('Database operation unavailable: '.$e->getCode()); reply(['error'=>['code'=>'DATA_UNAVAILABLE','message'=>'Servicio de datos no disponible.']],503); }
catch(Throwable $e) { error_log('API failure: '.get_class($e).' '.$e->getMessage().' @'.$e->getFile().':'.$e->getLine()); reply(['error'=>['code'=>'INTERNAL_ERROR','message'=>'No se pudo completar la operación.']],500); }
