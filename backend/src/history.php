<?php
declare(strict_types=1);

function history(array $u,string $path): never {
    $s=sector($u,$_GET['sectorId']??'');
    $cursor=$_GET['cursor']??'0';
    if(!is_string($cursor)||!preg_match('/^\d{1,20}$/D',$cursor)) fail(400,'INVALID_CURSOR','Cursor inválido.');
    $origin=$_GET['origin']??'REAL';
    if(!in_array($origin,['REAL','SIMULATED'],true)) fail(400,'INVALID_ORIGIN','Origen inválido.');
    $limit=filter_var($_GET['limit']??20,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>50]]);
    if($limit===false) fail(400,'INVALID_LIMIT','Límite entre 1 y 50.');

    $types=['ANOMALIA','NORMAL','ERROR_SENSOR','SIN_ENLACE','REINICIO','CALIBRANDO','PERFIL_NO_VALIDO','RECEPTOR_DESCONECTADO','RECEPTOR_RECONECTADO','EMISOR_DESCONECTADO','EMISOR_RECONECTADO','ERROR_COMUNICACION','SENSOR_CAIDO','SENSOR_RECUPERADO'];
    $type=$_GET['type']??'';
    if($type!==''&&!in_array($type,[...$types,'DESCONOCIDO'],true)&&(!is_string($type)||preg_match('/^FUTURO_[A-Z][A-Z0-9_]{0,31}$/D',$type)!==1)) fail(400,'INVALID_TYPE','Tipo de evento inválido.');
    $from=$_GET['from']??'';
    $to=$_GET['to']??'';
    foreach(['from'=>$from,'to'=>$to] as $field=>$date) {
        if(!is_string($date)) fail(400,'INVALID_DATE','Fecha inválida.');
        if($date!==''&&(!preg_match('/^\d{4}-\d{2}-\d{2}$/D',$date)||!checkdate((int)substr($date,5,2),(int)substr($date,8,2),(int)substr($date,0,4)))) fail(400,'INVALID_DATE','Fecha inválida.');
    }
    if($from!==''&&$to!==''&&$from>$to) fail(400,'INVALID_DATE_RANGE','La fecha inicial no puede ser posterior a la final.');

    $where=['g.sector_id=?','e.origin=?','e.id>?'];
    $params=[$s,$origin,$cursor];
    if($type!=='') { $where[]='e.type=?'; $params[]=$type; }
    if($from!=='') { $where[]='e.ingested_at>=?'; $params[]=$from.' 00:00:00.000'; }
    if($to!=='') { $where[]='e.ingested_at<DATE_ADD(?,INTERVAL 1 DAY)'; $params[]=$to.' 00:00:00.000'; }
    $whereSql=implode(' AND ',$where);
    $countWhere=array_slice($where,0,2);
    $countParams=[$s,$origin];
    if($type!=='') { $countWhere[]='e.type=?'; $countParams[]=$type; }
    if($from!=='') { $countWhere[]='e.ingested_at>=?'; $countParams[]=$from.' 00:00:00.000'; }
    if($to!=='') { $countWhere[]='e.ingested_at<DATE_ADD(?,INTERVAL 1 DAY)'; $countParams[]=$to.' 00:00:00.000'; }
    $total=(int)query('SELECT COUNT(*) FROM events e JOIN gateways g ON e.gateway_id=g.id WHERE '.implode(' AND ',$countWhere),$countParams)->fetchColumn();

    $rows=query('SELECT e.id,e.payload,e.ingested_at FROM events e JOIN gateways g ON e.gateway_id=g.id WHERE '.$whereSql.' ORDER BY e.id LIMIT '.($limit+1),$params)->fetchAll();
    $more=count($rows)>$limit;
    $rows=array_slice($rows,0,$limit);
    $items=array_map(fn($r)=>['storageId'=>(string)$r['id'],'ingestedAt'=>str_replace(' ','T',$r['ingested_at']).'Z','ingestionTimeSource'=>'SERVER_UTC','event'=>json_decode($r['payload'],true)],$rows);
    $cursorMissing=$cursor!=='0'&&!query('SELECT e.id FROM events e JOIN gateways g ON e.gateway_id=g.id WHERE e.id=? AND g.sector_id=? AND e.origin=?',[$cursor,$s,$origin])->fetch();
    $result=[
        'cursorDiscontinuity'=>(bool)$cursorMissing,'items'=>$items,
        'nextCursor'=>$more?(string)end($rows)['id']:null,
        'lastCursor'=>$rows?(string)end($rows)['id']:$cursor,
        'origin'=>$origin,'storage'=>'MYSQL','total'=>$total,'pageSize'=>$limit,
        'filters'=>['type'=>$type?:null,'from'=>$from?:null,'to'=>$to?:null],
        'historyCompleteness'=>'NOT_GUARANTEED','retentionDays'=>90,
        'description'=>'Eventos confirmados; la fecha corresponde a la ingesta del servidor, no al instante físico de la vibración.'
    ];
    if($path==='/api/v1/export/events.csv') {
        audit($u['id'],$s,'EXPORT_CSV',$origin);
        header('Content-Type: text/csv; charset=utf-8');
        header('Content-Disposition: attachment; filename="sismoalert-events.csv"');
        header('X-Next-Cursor: '.($result['nextCursor']??''));
        $out=fopen('php://output','w');
        fputcsv($out,['storage_id','origin','drill','node_id','node_boot_id','event_id','sequence','type','gateway_uptime_ms','measurement_time_source','ingested_at_utc','ingestion_time_source','freshness','latitude_deg','longitude_deg','profile_id','history_completeness','schema_version'],',','"','');
        foreach($items as $item) {
            $e=$item['event']??[]; $l=$e['locationSnapshot']??[];
            $cells=[$item['storageId'],$e['origin']??null,($e['drill']??false)?'true':'false',$e['nodeId']??null,$e['nodeBootId']??null,$e['id']??null,$e['sequence']??null,$e['type']??null,$e['receivedAtGatewayUptimeMs']??null,$e['timeSource']??null,$item['ingestedAt'],'SERVER_UTC',$e['freshness']??null,$l['latitude']??null,$l['longitude']??null,$e['profileId']??null,'NOT_GUARANTEED',1];
            $cells=array_map(fn($v)=>is_string($v)&&preg_match('/^[\s]*[=+\-@\t\r]/',$v)?"'".$v:$v,$cells);
            fputcsv($out,$cells,',','"','');
        }
        fclose($out); exit;
    }
    if($path==='/api/v1/export/events.json') {
        audit($u['id'],$s,'EXPORT_JSON',$origin);
        header('Content-Type: application/json; charset=utf-8');
        header('Content-Disposition: attachment; filename="sismoalert-events.json"');
    } elseif($path!=='/api/v1/events') fail(404,'NOT_FOUND','Ruta no disponible.');
    reply($result);
}
