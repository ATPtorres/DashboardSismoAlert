<?php
declare(strict_types=1);
final class ApiError extends RuntimeException {
    public function __construct(public int $status, public string $errorCode, string $message) { parent::__construct($message); }
}
function fail(int $status, string $code, string $message): never { throw new ApiError($status,$code,$message); }
function appSetting(string $key, mixed $default=null): mixed {
    $file=__DIR__.'/../config/xampp.local.php';
    static $local=null;
    if($local===null) $local=is_file($file)?require $file:[];
    $env=getenv($key);
    return $env!==false?$env:(is_array($local)?($local[$key]??$default):$default);
}
function db(): PDO {
    static $pdo;
    if (!$pdo) {
        $pdo = new PDO('mysql:host='.(appSetting('DB_HOST','db')).';dbname='.appSetting('MYSQL_DATABASE','sismoalert').';charset=utf8mb4', appSetting('MYSQL_USER','sismoapp'), appSetting('MYSQL_PASSWORD',''), [PDO::ATTR_TIMEOUT=>2,PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_EMULATE_PREPARES=>false,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]);
        $pdo->exec("SET time_zone = '+00:00'");
    }
    return $pdo;
}
function query(string $sql,array $args=[]): PDOStatement { $s=db()->prepare($sql); $s->execute($args); return $s; }
function transaction(callable $fn): mixed {
    db()->beginTransaction();
    try { $result=$fn(); db()->commit(); return $result; }
    catch(Throwable $e) { if(db()->inTransaction()) db()->rollBack(); throw $e; }
}
function reply(mixed $data,int $status=200): never {
    http_response_code($status); echo json_encode($data,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES); exit;
}
function body(): array {
    if (!str_starts_with($_SERVER['CONTENT_TYPE'] ?? '', 'application/json')) fail(400,'JSON_REQUIRED','Se requiere JSON.');
    if ((int)($_SERVER['CONTENT_LENGTH']??0)>65536) fail(413,'BODY_TOO_LARGE','Solicitud demasiado grande.');
    $raw=file_get_contents('php://input',false,null,0,65537);
    if(strlen($raw)>65536) fail(413,'BODY_TOO_LARGE','Solicitud demasiado grande.');
    try { $data=json_decode($raw,true,32,JSON_THROW_ON_ERROR); } catch(JsonException) { fail(400,'INVALID_JSON','JSON inválido.'); }
    if(!is_array($data) || array_is_list($data)) fail(400,'INVALID_JSON','Se requiere un objeto JSON.');
    return $data;
}
function textField(mixed $value,int $max=64): string {
    if(!is_string($value)||strlen($value)<1||strlen($value)>$max||preg_match('/[\x00-\x1f]/',$value)) fail(400,'INVALID_FIELD','Texto inválido.');
    return $value;
}
function identifier(mixed $value): string {
    $v=textField($value); if(!preg_match('/^[a-zA-Z0-9_.:-]+$/D',$v)) fail(400,'INVALID_ID','Identificador inválido.'); return $v;
}
function integer(mixed $v, int $max=9007199254740991): int {
    if(!is_int($v)||$v<0||$v>$max) fail(400,'INVALID_NUMBER','Entero fuera de rango.'); return $v;
}
function passwordValue(mixed $v): string { $s=textField($v,128); if(strlen($s)<12) fail(400,'WEAK_PASSWORD','Use al menos 12 caracteres.'); return $s; }
function hashPassword(string $p): string {
    if(!defined('PASSWORD_ARGON2ID')) throw new RuntimeException('Argon2id required');
    return password_hash($p,PASSWORD_ARGON2ID,['memory_cost'=>65536,'time_cost'=>3,'threads'=>1]);
}
function scopes(string $id): array { return array_column(query('SELECT sector_id FROM user_sector_access WHERE user_id=? ORDER BY sector_id',[$id])->fetchAll(),'sector_id'); }
function csrfToken(string $token): string { return hash('sha256','csrf:'.$token); }
function sessionCookieName(): string {
    return parse_url((string)appSetting('APP_ORIGIN','https://localhost:8443'),PHP_URL_SCHEME)==='https'?'__Host-sismo_session':'sismo_session';
}
function sessionToken(): string { return (string)($_COOKIE[sessionCookieName()]??''); }
function sessionUser(bool $admin=false,bool $mutate=false): array {
    $token=sessionToken();
    if(!preg_match('/^[a-f0-9]{64}$/D',$token)) fail(401,'SESSION_REQUIRED','Inicie sesión.');
    $u=query('SELECT u.id,u.username,u.role,u.auth_version FROM sessions s JOIN users u ON u.id=s.user_id WHERE s.token_hash=? AND s.expires_at>UTC_TIMESTAMP(3) AND u.active=1 AND s.auth_version=u.auth_version',[hash('sha256',$token)])->fetch();
    if(!$u) fail(401,'SESSION_EXPIRED','La sesión terminó.');
    if($admin && $u['role']!=='ADMINISTRADOR') fail(403,'FORBIDDEN','Permiso de administrador requerido.');
    if($mutate && !hash_equals(csrfToken($token),$_SERVER['HTTP_X_CSRF_TOKEN']??'')) fail(403,'CSRF','Solicitud no autorizada.');
    $u['id']=(string)$u['id']; $u['sectors']=scopes($u['id']); unset($u['auth_version']);
    return $u;
}
function sector(array $u,mixed $value): string {
    $s=identifier($value); if(!in_array($s,$u['sectors'],true)) fail(403,'SECTOR_FORBIDDEN','Sector fuera de su alcance.'); return $s;
}
function scopeList(array $u,mixed $value): array {
    if(!is_array($value)||!array_is_list($value)||count($value)<1||count($value)>50) fail(400,'INVALID_SECTORS','Seleccione sectores.');
    return array_values(array_unique(array_map(fn($s)=>sector($u,$s),$value)));
}
function roleValue(mixed $v): string { if(!in_array($v,['USUARIO','ADMINISTRADOR'],true)) fail(400,'INVALID_ROLE','Rol inválido.'); return $v; }
function audit(?string $actor,string $sector,string $action,string $resource,string $outcome='OK'): void {
    query('INSERT INTO audit_logs(actor_id,sector_id,action,resource,outcome,correlation_id) VALUES (?,?,?,?,?,?)',[$actor,$sector,$action,$resource,$outcome,bin2hex(random_bytes(16))]);
}
function cookie(string $value,int $expires): void {
    $secure=parse_url((string)appSetting('APP_ORIGIN','https://localhost:8443'),PHP_URL_SCHEME)==='https';
    setcookie(sessionCookieName(),$value,['expires'=>$expires,'path'=>'/','secure'=>$secure,'httponly'=>true,'samesite'=>'Strict']);
}
function noExtra(array $data,array $keys): void { if(array_diff(array_keys($data),$keys)) fail(400,'UNKNOWN_FIELD','Campo no permitido.'); }
function canonical(mixed $v): mixed { if(!is_array($v)) return $v; if(!array_is_list($v)) ksort($v); return array_map('canonical',$v); }
function contentHash(array $v): string { return hash('sha256',json_encode(canonical($v),JSON_THROW_ON_ERROR|JSON_PRESERVE_ZERO_FRACTION)); }

// Estado de la alerta manual: fila única por sector (tabla manual_alerts), lectura O(1) en cada sondeo.
function manualAlertState(?array $sectors): array {
    $fallback=['active'=>false,'sectorId'=>null,'updatedAt'=>null];
    $where=[]; $params=[];
    if($sectors!==null) {
        if(count($sectors)===0) return $fallback;
        $marks=implode(',',array_fill(0,count($sectors),'?'));
        $where[]="m.sector_id IN ($marks)"; $params=array_values($sectors);
    }
    try {
        $sql='SELECT m.sector_id,m.active,m.updated_at FROM manual_alerts m '.($where?'WHERE '.implode(' AND ',$where).' ':'').'ORDER BY m.updated_at DESC LIMIT 1';
        $r=query($sql,$params)->fetch();
    } catch(Throwable) { return $fallback; }
    if(!$r||!$r['active']) return $fallback;
    return ['active'=>true,'sectorId'=>(string)$r['sector_id'],'updatedAt'=>str_replace(' ','T',$r['updated_at']).'Z'];
}
function manualAlertFor(string $sector): ?array {
    try { $r=query('SELECT active,updated_at FROM manual_alerts WHERE sector_id=?',[$sector])->fetch(); }
    catch(Throwable) { return null; }
    if(!$r) return null;
    return ['active'=>(bool)$r['active'],'updatedAt'=>str_replace(' ','T',$r['updated_at']).'Z'];
}
// Link reported by the USB serial collector, stored by /internal/v1/ingest/serial-status.
function serialConnection(): array {
    $fallback=['status'=>'SIN DISPOSITIVO','port'=>null,'source'=>'SERIAL','detail'=>'Sin reporte del colector serial.','ageMs'=>null];
    try {
        $r=query("SELECT s.status,s.port,s.source,s.detail,
                  GREATEST(0,TIMESTAMPDIFF(MICROSECOND,s.updated_at,UTC_TIMESTAMP(3))/1000) AS age_ms
                  FROM gateway_status s JOIN gateways g ON g.id=s.gateway_id
                  WHERE g.active=1 AND g.origin='REAL' ORDER BY s.updated_at DESC LIMIT 1")->fetch();
    } catch(Throwable) { return $fallback; }
    if(!$r) return $fallback;
    return ['status'=>$r['status'],'port'=>$r['port'],'source'=>$r['source'],'detail'=>$r['detail'],'ageMs'=>max(0,(int)$r['age_ms'])];
}
// Minimal public status for the anonymous mobile client.
function publicStatus(): array {
    $estado='SIN_ENLACE';
    $source='UNKNOWN';$receivedAt=null;$ageMs=null;$linkState='UNKNOWN';
    try {
        // El índice (node_id, id) resuelve "última muestra por nodo" con una
        // búsqueda; el ORDER BY global anterior ordenaba ~60k filas (0,2-0,3 s)
        // en cada ingesta y bloqueaba la transición de estado.
        $r=query("SELECT ts.payload,ts.ingested_at,
                    GREATEST(0,TIMESTAMPDIFF(MICROSECOND,ts.ingested_at,UTC_TIMESTAMP(3))/1000) AS age_ms
                  FROM telemetry_summaries ts JOIN nodes n ON n.id=ts.node_id JOIN gateways g ON g.id=n.gateway_id
                  WHERE g.active=1 AND g.origin='REAL'
                    AND ts.id=(SELECT MAX(t2.id) FROM telemetry_summaries t2 WHERE t2.node_id=n.id)
                  ORDER BY ts.id DESC LIMIT 1")->fetch();
        if($r) {
            $p=json_decode($r['payload'],true)?:[];
            $ageMs=(int)$r['age_ms'];$link=$ageMs<2500&&($p['link']??false)===true;
            $source='TELEMETRY';$receivedAt=str_replace(' ','T',$r['ingested_at']).'Z';
            $linkState=$link?'CONNECTED':'STALE';
            $raw=(string)($p['detectionState']??'');
            $estado=!$link?'SIN_ENLACE':match($raw){
                'NORMAL'=>'NORMAL','ALERTA'=>'ALERTA','REFERENCIA'=>'REFERENCIA','ERROR_SENSOR'=>'ERROR_SENSOR',
                'SIN_ENLACE'=>'SIN_ENLACE','DESCONOCIDO'=>'DESCONOCIDO',default=>'DESCONOCIDO'
            };
        }
    } catch(Throwable) {}
    $manual=manualAlertState(null);
    if($manual['active']) {$estado='ALERTA';$source='MANUAL';$receivedAt=$manual['updatedAt'];}
    return ['estado'=>$estado,'source'=>$source,'receivedAtUtc'=>$receivedAt,'ageMs'=>$ageMs,
        'linkState'=>$linkState,'staleAfterMs'=>2500];
}
function publicState(?array $authorizedSectors=null): array {
    $available=false; try { query('SELECT 1'); $available=true; } catch(Throwable) {}
    $nodes=[]; $events=[]; $gateway=null;
    if($available && is_array($authorizedSectors) && count($authorizedSectors)>0) {
        $marks=implode(',',array_fill(0,count($authorizedSectors),'?'));
        $sql="SELECT n.public_id,g.id AS gateway_id,g.sector_id,ts.node_boot_id,ts.sequence,ts.payload,ts.ingested_at,
              GREATEST(0,TIMESTAMPDIFF(MICROSECOND,ts.ingested_at,UTC_TIMESTAMP(3))/1000) AS age_ms,
              lv.version AS location_version,lv.latitude AS configured_latitude,lv.longitude AS configured_longitude,
              lv.radius_m AS configured_radius_m,lv.physical_installation_verified AS configured_installation_verified
              FROM nodes n JOIN gateways g ON g.id=n.gateway_id
              JOIN telemetry_summaries ts ON ts.id=(SELECT t2.id FROM telemetry_summaries t2 WHERE t2.node_id=n.id ORDER BY t2.id DESC LIMIT 1)
              LEFT JOIN node_location_versions lv ON lv.node_id=n.id
                AND lv.version=(SELECT MAX(lv2.version) FROM node_location_versions lv2 WHERE lv2.node_id=n.id)
              WHERE g.active=1 AND g.origin='REAL' AND g.sector_id IN ($marks)
              ORDER BY ts.id DESC LIMIT 20";
        foreach(query($sql,array_values($authorizedSectors))->fetchAll() as $r) {
            $p=json_decode($r['payload'],true);
            if(!is_array($p)) continue;
            $age=max(0,(int)$r['age_ms']);
            $link=$age<2500 && ($p['link']??false)===true;
            $sensorOk=($p['sensorOK']??false)===true;
            $raw=(string)($p['detectionState']??'DESCONOCIDO');
            $detection=match($raw) {'NORMAL'=>'NORMAL','ALERTA'=>'ANOMALIA','REFERENCIA'=>'CALIBRANDO','ERROR_SENSOR'=>'NO_DISPONIBLE',default=>'NO_DISPONIBLE'};
            if(!$link) $detection='NO_DISPONIBLE';
            $location=$p['locationSnapshot']??null;
            $axes=($p['valid']??false)===true && $link ? ($p['accelerationG']??null) : null;
            $nodes[]=[
                'id'=>(string)$r['public_id'],'gatewayId'=>(string)$r['gateway_id'],'sectorId'=>(string)$r['sector_id'],
                'bootId'=>(string)$r['node_boot_id'],'sequence'=>(int)$r['sequence'],
                'lastRxAgeMs'=>$age,'staleAfterMs'=>2500,'linkState'=>$link?'VIGENTE':'SIN_ENLACE',
                'receivedAtUtc'=>str_replace(' ','T',$r['ingested_at']).'Z',
                'sensorState'=>$sensorOk?'OK':($raw==='ERROR_SENSOR'?'ERROR_SENSOR':'DESCONOCIDO'),
                'detectionState'=>$detection,
                'measurement'=>['valid'=>is_array($axes),'accelerationG'=>is_array($axes)?$axes:null,
                    'gyroscopeDps'=>$p['gyroscopeDps']??null,'changeG'=>$p['changeG']??null,'rssiDbm'=>$p['rssiDbm']??null],
                'calibration'=>['status'=>($p['referenceReady']??false)?'PROVISIONAL_REFERENCE':'PENDING','profileId'=>null],
                'location'=>is_array($location)?$location:null,'drill'=>(bool)($p['drill']??false),
                'configuredLocation'=>$r['location_version']===null?null:[
                    'version'=>(int)$r['location_version'],'latitude'=>(float)$r['configured_latitude'],
                    'longitude'=>(float)$r['configured_longitude'],
                    'radiusM'=>$r['configured_radius_m']===null?null:(float)$r['configured_radius_m'],
                    'source'=>'ADMIN_CONFIG','physicalInstallationVerified'=>(bool)$r['configured_installation_verified'],
                    'appliedToHardware'=>false
                ],
                'diagnostics'=>['eventNumber'=>$p['eventNumber']??0,'confirmedEventNumber'=>$p['confirmedEventNumber']??0,'noAck'=>$p['noAck']??false],
            ];
            if($gateway===null) $gateway=['id'=>(string)$r['gateway_id'],'bootId'=>(string)$r['gateway_id']];
        }
        $eventRows=query("SELECT e.id,e.gateway_id,g.sector_id,e.payload,e.ingested_at FROM events e JOIN gateways g ON g.id=e.gateway_id
            WHERE g.active=1 AND g.origin='REAL' AND g.sector_id IN ($marks)
            ORDER BY e.id DESC LIMIT 100",array_values($authorizedSectors))->fetchAll();
        foreach($eventRows as $row) {
            $event=json_decode($row['payload'],true);
            if(is_array($event)) {
                $event['storageId']=(string)$row['id'];
                $event['gatewayId']=(string)$row['gateway_id'];
                $event['sectorId']=(string)$row['sector_id'];
                $event['ingestedAt']=str_replace(' ','T',$row['ingested_at']).'Z';
                $events[]=$event;
            }
        }
    }
    $manual=manualAlertState($authorizedSectors);
    if($authorizedSectors===null) $manual['sectorId']=null;
    return [
        'schemaVersion'=>1,'dataOrigin'=>'REAL','gateway'=>$gateway,'nodes'=>$nodes,
        'receiverConnection'=>$nodes?'DISPONIBLE':'NO_DISPONIBLE',
        'serialConnection'=>serialConnection(),'manualAlert'=>$manual,
        'message'=>$nodes?'Telemetría REAL recibida desde SismoAlert Integral V3.':'Esperando la primera telemetría del receptor ESP32.',
        'services'=>['identityApi'=>$available?'AVAILABLE':'UNAVAILABLE','database'=>$available?'AVAILABLE':'UNAVAILABLE'],
        'capabilities'=>['configWrite'=>false,'windowMetrics'=>false,'eventHistory'=>$available,'telemetryIngestion'=>true],
        'events'=>$events,'notices'=>[],
        'demoEnabled'=>in_array(appSetting('DEMO_ENABLED','false'),[true,'true',1,'1'],true)
    ];
}
