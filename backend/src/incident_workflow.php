<?php
declare(strict_types=1);

function incidentStatuses(): array {
    return ['PENDING','ACKNOWLEDGED','IN_PROGRESS','RESOLVED'];
}

function incidentId(string $value): string {
    if(!preg_match('/^[1-9]\d{0,19}$/D',$value)) fail(400,'INVALID_INCIDENT','Incidente inválido.');
    return $value;
}

function handleIncidents(array $u,string $path,string $method): never {
    if($path==='/api/v1/incidents'&&$method==='GET') {
        $s=sector($u,$_GET['sectorId']??'');
        $origin=$_GET['origin']??'REAL';
        if(!is_string($origin)||!in_array($origin,['REAL','SIMULATED'],true))fail(400,'INVALID_ORIGIN','Origen inválido.');
        $status=$_GET['status']??'';
        if($status!==''&&(!is_string($status)||!in_array($status,incidentStatuses(),true)))fail(400,'INVALID_STATUS','Estado de incidente inválido.');
        $cursor=$_GET['cursor']??'';
        if(!is_string($cursor)||($cursor!==''&&!preg_match('/^[1-9]\d{0,19}$/D',$cursor)))fail(400,'INVALID_CURSOR','Cursor inválido.');
        $limit=filter_var($_GET['limit']??20,FILTER_VALIDATE_INT,['options'=>['min_range'=>1,'max_range'=>50]]);
        if($limit===false)fail(400,'INVALID_LIMIT','Límite entre 1 y 50.');
        $filters=['g.sector_id=?','e.type=?','e.drill=0','e.origin=?'];
        $filterArgs=[$s,'ANOMALIA',$origin];
        if($status!==''){$filters[]='COALESCE(c.status,?)=?';array_push($filterArgs,'PENDING',$status);}
        $filterSql=implode(' AND ',$filters);
        $total=(int)query("SELECT COUNT(*) FROM events e JOIN gateways g ON g.id=e.gateway_id
            LEFT JOIN incident_cases c ON c.event_id=e.id WHERE $filterSql",$filterArgs)->fetchColumn();
        $cursorSql=$cursor!==''?' AND e.id<?':'';
        $rows=query("SELECT e.id,e.payload,e.ingested_at,c.status,c.assignee_id,c.updated_at,u.username AS assignee_name
            FROM events e JOIN gateways g ON g.id=e.gateway_id
            LEFT JOIN incident_cases c ON c.event_id=e.id LEFT JOIN users u ON u.id=c.assignee_id
            WHERE $filterSql$cursorSql ORDER BY e.id DESC LIMIT ".($limit+1),$cursor!==''?[...$filterArgs,$cursor]:$filterArgs)->fetchAll();
        $more=count($rows)>$limit;$rows=array_slice($rows,0,$limit);
        $items=[];
        foreach($rows as $r) {
            $event=json_decode($r['payload'],true);
            if(!is_array($event))continue;
            $items[]=[
                'storageId'=>(string)$r['id'],'eventId'=>(string)($event['id']??''),
                'nodeId'=>(string)($event['nodeId']??''),'origin'=>(string)($event['origin']??$origin),
                'ingestedAt'=>str_replace(' ','T',$r['ingested_at']).'Z',
                'freshness'=>(string)($event['freshness']??'UNKNOWN'),
                'status'=>$r['status']??'PENDING',
                'assigneeId'=>$r['assignee_id']===null?null:(string)$r['assignee_id'],
                'assigneeName'=>$r['assignee_name'],
                'updatedAt'=>$r['updated_at']===null?null:str_replace(' ','T',$r['updated_at']).'Z'
            ];
        }
        reply(['items'=>$items,'total'=>$total,'pageSize'=>$limit,'origin'=>$origin,'status'=>$status?:null,
            'nextCursor'=>$more?(string)end($rows)['id']:null,'historyCompleteness'=>'NOT_GUARANTEED']);
    }

    if(preg_match('#^/api/v1/incidents/([1-9][0-9]*)/activity$#D',$path,$match)&&$method==='GET') {
        $s=sector($u,$_GET['sectorId']??'');$id=incidentId($match[1]);
        $event=query("SELECT e.id,e.payload,e.ingested_at FROM events e JOIN gateways g ON g.id=e.gateway_id
            WHERE e.id=? AND g.sector_id=? AND e.type='ANOMALIA' AND e.drill=0 LIMIT 1",[$id,$s])->fetch();
        if(!$event)fail(404,'INCIDENT_NOT_FOUND','Incidente no encontrado.');
        $payload=json_decode($event['payload'],true);
        $items=[['id'=>'event:'.(string)$event['id'],'action'=>'INCIDENT_CREATED','actorId'=>null,'actorName'=>'Sistema',
            'previousStatus'=>null,'status'=>'PENDING','previousAssigneeId'=>null,'assigneeId'=>null,'assigneeName'=>null,
            'note'=>null,'createdAt'=>str_replace(' ','T',$event['ingested_at']).'Z',
            'eventId'=>(string)($payload['id']??'')]];
        $rows=query("SELECT a.id,a.actor_id,actor.username AS actor_name,a.action,a.previous_status,a.status,
                a.previous_assignee_id,a.assignee_id,assigned.username AS assignee_name,a.note,a.created_at
            FROM incident_activity a JOIN users actor ON actor.id=a.actor_id
            LEFT JOIN users assigned ON assigned.id=a.assignee_id
            WHERE a.event_id=? AND a.sector_id=? ORDER BY a.id",[$id,$s])->fetchAll();
        foreach($rows as $r)$items[]=[
            'id'=>(string)$r['id'],'action'=>$r['action'],'actorId'=>(string)$r['actor_id'],'actorName'=>$r['actor_name'],
            'previousStatus'=>$r['previous_status'],'status'=>$r['status'],
            'previousAssigneeId'=>$r['previous_assignee_id']===null?null:(string)$r['previous_assignee_id'],
            'assigneeId'=>$r['assignee_id']===null?null:(string)$r['assignee_id'],'assigneeName'=>$r['assignee_name'],
            'note'=>$r['note'],'createdAt'=>str_replace(' ','T',$r['created_at']).'Z'
        ];
        reply(['storageId'=>(string)$id,'items'=>$items,'historyCompleteness'=>'NOT_GUARANTEED']);
    }

    if(preg_match('#^/api/v1/incidents/([1-9][0-9]*)$#D',$path,$match)&&$method==='PATCH') {
        $id=incidentId($match[1]);$b=body();noExtra($b,['status','assigneeId','note']);
        if(!$b)fail(400,'EMPTY_UPDATE','Indique un cambio de estado, responsable o nota.');
        if(array_key_exists('status',$b)&&(!is_string($b['status'])||!in_array($b['status'],incidentStatuses(),true)))fail(400,'INVALID_STATUS','Estado de incidente inválido.');
        $assigneeId=null;
        if(array_key_exists('assigneeId',$b)&&$b['assigneeId']!==null) {
            $value=$b['assigneeId'];
            if(is_int($value))$value=(string)$value;
            if(!is_string($value)||!preg_match('/^[1-9]\d{0,19}$/D',$value))fail(400,'INVALID_ASSIGNEE','Responsable inválido.');
            $assigneeId=$value;
        }
        $note=null;
        if(array_key_exists('note',$b)) {
            $note=$b['note'];
            if(!is_string($note)||trim($note)===''||strlen($note)>2000||preg_match('/[\x00-\x08\x0B\x0C\x0E-\x1F]/',$note))fail(400,'INVALID_NOTE','La nota debe tener entre 1 y 2000 bytes.');
        }
        $result=transaction(function()use($id,$b,$assigneeId,$note){
            query('SELECT id FROM auth_lock WHERE id=1 FOR UPDATE');
            $actor=sessionUser(true,true);
            $event=query("SELECT e.id,g.sector_id FROM events e JOIN gateways g ON g.id=e.gateway_id
                WHERE e.id=? AND e.type='ANOMALIA' AND e.drill=0 FOR UPDATE",[$id])->fetch();
            if(!$event)fail(404,'INCIDENT_NOT_FOUND','Incidente no encontrado.');
            $s=sector($actor,$event['sector_id']);
            query('INSERT IGNORE INTO incident_cases(event_id,sector_id) VALUES (?,?)',[$id,$s]);
            $current=query('SELECT status,assignee_id FROM incident_cases WHERE event_id=? FOR UPDATE',[$id])->fetch();
            $oldStatus=$current['status'];$oldAssignee=$current['assignee_id']===null?null:(string)$current['assignee_id'];
            $newStatus=array_key_exists('status',$b)?$b['status']:$oldStatus;
            $newAssignee=array_key_exists('assigneeId',$b)?$assigneeId:$oldAssignee;
            if(array_key_exists('assigneeId',$b)&&$assigneeId!==null&&$assigneeId!==$oldAssignee) {
                $assignee=query('SELECT u.id FROM users u JOIN user_sector_access a ON a.user_id=u.id
                    WHERE u.id=? AND u.active=1 AND a.sector_id=?',[$assigneeId,$s])->fetch();
                if(!$assignee)fail(400,'INVALID_ASSIGNEE','El responsable debe ser una cuenta activa del sector.');
            }
            $statusChanged=$newStatus!==$oldStatus;$assigneeChanged=$newAssignee!==$oldAssignee;
            if(!$statusChanged&&!$assigneeChanged&&$note===null)
                return ['unchanged'=>true,'status'=>$oldStatus,'assigneeId'=>$oldAssignee];
            $changes=(int)$statusChanged+(int)$assigneeChanged+(int)($note!==null);
            $action=$changes>1?'UPDATE':($statusChanged?'STATUS_CHANGE':($assigneeChanged?'ASSIGNMENT_CHANGE':'NOTE'));
            query("UPDATE incident_cases SET status=?,assignee_id=?,updated_by=?,updated_at=UTC_TIMESTAMP(3),
                resolved_at=IF(?='RESOLVED',COALESCE(resolved_at,UTC_TIMESTAMP(3)),NULL) WHERE event_id=?",
                [$newStatus,$newAssignee,$actor['id'],$newStatus,$id]);
            query('INSERT INTO incident_activity(event_id,sector_id,actor_id,action,previous_status,status,previous_assignee_id,assignee_id,note)
                VALUES (?,?,?,?,?,?,?,?,?)',[$id,$s,$actor['id'],$action,$oldStatus,$newStatus,$oldAssignee,$newAssignee,$note]);
            audit($actor['id'],$s,'INCIDENT_UPDATE',(string)$id);
            $updated=query('SELECT updated_at FROM incident_cases WHERE event_id=?',[$id])->fetchColumn();
            return ['unchanged'=>false,'status'=>$newStatus,'assigneeId'=>$newAssignee,'updatedAt'=>str_replace(' ','T',$updated).'Z'];
        });
        reply(['ok'=>true,...$result]);
    }

    fail(404,'NOT_FOUND','Ruta de incidentes no disponible.');
}
