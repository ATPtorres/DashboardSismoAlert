"""Real HTTPS/PHP/MySQL integration. ONLY the isolated sismoalert-test stack."""
import concurrent.futures, copy, datetime, http.cookiejar, json, pathlib, secrets, ssl, subprocess, time, urllib.request, urllib.error, uuid
ROOT=pathlib.Path(__file__).resolve().parents[1]
DC=['docker','compose','-p','sismoalert-test','-f','compose.yaml','-f','deploy/test.yaml']
BASE='https://localhost:9443'
TLS=ssl.create_default_context(cafile=str(ROOT/'.local/tls/ca.crt'))
passed=0

def cmd(args, data=None):
    return subprocess.run(DC+args,cwd=ROOT,input=data,text=True,capture_output=True,check=True).stdout

def sql(value):
    return cmd(['exec','-T','db','sh','-c','MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot "$MYSQL_DATABASE" --batch --skip-column-names'],value)

class Client:
    def __init__(self):
        self.jar=http.cookiejar.CookieJar();self.csrf=None
        self.opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),urllib.request.HTTPSHandler(context=TLS),urllib.request.HTTPCookieProcessor(self.jar))
    def call(self,path,method='GET',body=None,expected=200,headers=None):
        h={'Origin':BASE}
        if body is not None:h['Content-Type']='application/json'
        if self.csrf:h['X-CSRF-Token']=self.csrf
        h.update(headers or {})
        request=urllib.request.Request(BASE+path,data=json.dumps(body).encode() if body is not None else None,headers=h,method=method)
        try:response=self.opener.open(request,timeout=10)
        except urllib.error.HTTPError as error:response=error
        raw=response.read().decode()
        assert response.code==expected, (path,response.code,expected,raw)
        return json.loads(raw) if 'application/json' in response.headers.get('Content-Type','') else raw
    def login(self,name,password):
        r=self.call('/api/v1/session','POST',{'username':name,'password':password});self.csrf=r['csrfToken'];return r

def check(name,fn):
    global passed
    fn();passed+=1;print('PASS',name,flush=True)

def assert_true(condition,detail='condition failed'):
    if not condition:raise AssertionError(detail)

def wait_for_database(timeout=90):
    deadline=time.monotonic()+timeout
    last_error='database did not become ready'
    while time.monotonic()<deadline:
        result=subprocess.run(
            DC+['exec','-T','db','sh','-c','MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot "$MYSQL_DATABASE" --batch --skip-column-names -e "SELECT 1"'],
            cwd=ROOT,text=True,capture_output=True)
        if result.returncode==0:return
        last_error=(result.stderr or result.stdout).strip() or last_error
        time.sleep(1)
    raise RuntimeError(f'test database readiness timed out: {last_error}')

def main():
    # Safe reruns reset only the disposable test database selected by the fixed compose project.
    wait_for_database()
    sql('SET FOREIGN_KEY_CHECKS=0;\n'+''.join('DROP TABLE IF EXISTS '+t+';\n' for t in ['incident_activity','incident_cases','node_location_versions','push_deliveries','push_outbox','push_state','device_tokens','push_rate_limits','gateway_status','manual_alerts','schema_migrations','auth_lock','users','sectors','user_sector_access','sessions','login_attempts','gateways','nodes','events','telemetry_summaries','config_versions','audit_logs'])+'SET FOREIGN_KEY_CHECKS=1;')
    sql((ROOT/'backend/migrations/001.sql').read_text())
    sql((ROOT/'backend/migrations/003.sql').read_text())
    sql((ROOT/'backend/migrations/004.sql').read_text())
    sql((ROOT/'backend/migrations/006.sql').read_text())
    sql((ROOT/'backend/migrations/007.sql').read_text())
    sql("REVOKE ALL PRIVILEGES ON sismoalert.* FROM 'sismoapp'@'%'; GRANT SELECT,INSERT,UPDATE,DELETE ON sismoalert.* TO 'sismoapp'@'%';")
    adminpass=secrets.token_urlsafe(24);userpass=secrets.token_urlsafe(24);device=secrets.token_hex(32)
    cmd(['exec','-T','app','php','/app/backend/bin/admin.php','bootstrap','admin'],adminpass)
    cmd(['exec','-T','app','php','/app/backend/bin/admin.php','provision-device','DEMO-GW','S01','1','SIMULATED'],device)
    real_device=secrets.token_hex(32)
    cmd(['exec','-T','app','php','/app/backend/bin/admin.php','provision-device','REAL-GW','S01','1','REAL'],real_device)
    anonymous=Client();admin=Client();regular=Client()
    check('public projection contains no coordinates, users or diagnostic',lambda: assert_public(anonymous.call('/api/v1/public/state')))
    initial_public_status=anonymous.call('/api/public/status')
    check('public status includes explicit source and freshness metadata',lambda:assert_true(
        initial_public_status['source']=='UNKNOWN' and initial_public_status['ageMs'] is None
        and initial_public_status['linkState']=='UNKNOWN' and 'receivedAtUtc' in initial_public_status,
        initial_public_status))
    check('anonymous diagnostics denied',lambda:anonymous.call('/api/v1/info',expected=401))
    check('legacy route fails closed pending real firmware',lambda:anonymous.call('/api/estado',expected=501))
    check('untrusted origin rejected before login',lambda:anonymous.call('/api/v1/session','POST',{'username':'admin','password':adminpass},expected=403,headers={'Origin':'https://evil.invalid'}))
    check('host validation',lambda:anonymous.call('/api/v1/public/state',expected=403,headers={'Host':'evil.invalid'}))
    admin.login('admin',adminpass)
    installation=str(uuid.uuid4());push_token='test-'+secrets.token_hex(32)
    check('anonymous push token registration',lambda:anonymous.call('/api/public/push/token','POST',{'installationId':installation,'token':push_token,'platform':'android','appVersion':'1.0.0'}))
    assert sql("SELECT COUNT(*) FROM device_tokens").strip()=='1'
    check('duplicate push registration is idempotent',lambda:anonymous.call('/api/public/push/token','POST',{'installationId':installation,'token':push_token,'platform':'android','appVersion':'1.0.0'}));assert sql("SELECT COUNT(*) FROM device_tokens").strip()=='1'
    check('invalid push token rejected',lambda:anonymous.call('/api/public/push/token','POST',{'installationId':str(uuid.uuid4()),'token':'short'},expected=400))
    check('push self-test cannot target an unregistered installation',lambda:anonymous.call(
        '/api/public/push/test','POST',{'installationId':str(uuid.uuid4())},expected=404))
    check('push token revocation removes ciphertext',lambda:anonymous.call('/api/public/push/token/revoke','POST',{'installationId':installation,'token':push_token}));assert sql("SELECT COUNT(*) FROM device_tokens").strip()=='0'
    installation_b=str(uuid.uuid4());push_token_b='test-'+secrets.token_hex(32)
    check('active token retained for transition delivery',lambda:anonymous.call('/api/public/push/token','POST',{'installationId':installation_b,'token':push_token_b,'platform':'android','appVersion':'1.0.0'}))
    cookie=next(iter(admin.jar));assert cookie.secure and cookie.has_nonstandard_attr('HttpOnly') and cookie.get_nonstandard_attr('SameSite')=='Strict';passed_cookie=True
    check('secure HttpOnly SameSite session cookie',lambda:bool(passed_cookie))
    uid=admin.call('/api/v1/users','POST',{'username':"operator' OR 1=1 --",'password':userpass,'role':'USUARIO','sectors':['S01']},expected=201)['id']
    check('SQL-looking username treated as literal data',lambda:regular.login("operator' OR 1=1 --",userpass))
    for path in ['/api/v1/info','/api/v1/users','/api/v1/events?sectorId=S01','/api/v1/incidents?sectorId=S01','/api/v1/config?sectorId=S01','/api/v1/node-locations?sectorId=S01','/api/v1/audit?sectorId=S01','/api/v1/users/'+uid+'/sessions','/api/v1/manual-alert','/api/v1/export/events.csv?sectorId=S01']:
        check('USUARIO denied '+path,lambda p=path:regular.call(p,expected=403))
    check('regular user can read authorized state',lambda:regular.call('/api/v1/state'))
    accounts=admin.call('/api/v1/users')['users']
    regular_account=next(account for account in accounts if account['id']==uid)
    check('account activity reports last login and active sessions',lambda:assert_true(regular_account['last_login_at'] and regular_account['active_sessions']==1,regular_account))
    check('CSRF mutation rejected',lambda:admin.call('/api/v1/config','PATCH',{'sectorId':'S01','expectedVersion':0,'notice':'x'},expected=403,headers={'X-CSRF-Token':'wrong'}))
    check('last administrator cannot be deactivated',lambda:admin.call('/api/v1/users/1','PATCH',{'active':False},expected=409))
    check('sector ID tampering rejected',lambda:admin.call('/api/v1/events?sectorId=S02',expected=403))
    check('cannot grant sectors outside own scope',lambda:admin.call('/api/v1/users/'+uid,'PATCH',{'sectors':['S02']},expected=403))
    check('configuration stored with version',lambda:admin.call('/api/v1/config','PATCH',{'sectorId':'S01','expectedVersion':0,'notice':'<script>alert(1)</script>'}))
    check('optimistic concurrency rejects stale version',lambda:admin.call('/api/v1/config','PATCH',{'sectorId':'S01','expectedVersion':0,'notice':'stale'},expected=409))
    locations=admin.call('/api/v1/node-locations?sectorId=S01')['nodes'];assert len(locations)==1 and locations[0]['version']==0
    location_body={'sectorId':'S01','gatewayId':'REAL-GW','nodeId':'1','expectedVersion':0,'latitude':-17.4,'longitude':-66.15,'radiusM':125.5,'physicalInstallationVerified':False}
    location_result=admin.call('/api/v1/node-locations','PATCH',location_body);assert location_result=={'version':1,'appliedToHardware':False}
    check('node location is versioned and explicitly not applied to hardware',lambda:bool(location_result))
    changed_location=admin.call('/api/v1/node-locations?sectorId=S01')['nodes'][0]['location']
    assert changed_location['latitude']==-17.4 and changed_location['radiusM']==125.5 and changed_location['appliedToHardware'] is False
    check('authorized node-location read returns the saved version',lambda:bool(changed_location))
    check('node-location optimistic concurrency rejects stale version',lambda:admin.call('/api/v1/node-locations','PATCH',location_body,expected=409))
    invalid_location=dict(location_body,expectedVersion=1,latitude=91)
    check('node-location validation rejects out-of-range coordinates',lambda:admin.call('/api/v1/node-locations','PATCH',invalid_location,expected=400))
    check('node-location sector tampering rejected',lambda:admin.call('/api/v1/node-locations?sectorId=S02',expected=403))
    wrong_gateway=dict(location_body,gatewayId='DEMO-GW',expectedVersion=1)
    check('node-location gateway identity is checked for duplicate node IDs',lambda:admin.call('/api/v1/node-locations','PATCH',wrong_gateway,expected=404))
    check('configured coordinates appear only in authenticated authorized state',lambda:assert_public(anonymous.call('/api/v1/public/state')))
    check('node-location change is audited',lambda:assert_audit(admin.call('/api/v1/audit?sectorId=S01'), 'NODE_LOCATION_UPDATE'))
    state=regular.call('/api/v1/state');assert state['notices'][0]['text']=='<script>alert(1)</script>'
    check('unknown hardware controls rejected',lambda:admin.call('/api/v1/commands','POST',{},expected=501))
    e={'id':'evt-1','nodeId':'1','nodeBootId':'test-boot','sequence':1,'type':'ANOMALIA','origin':'SIMULATED','drill':False,'receivedAtGatewayUptimeMs':200,'freshness':'CURRENT','locationSnapshot':{'latitude':-17.39779,'longitude':-66.14954,'source':'CONFIGURED_DEMO_REFERENCE','physicalInstallationVerified':False},'profileId':None,'timeSource':'UNSYNCED','utc':None}
    h={'Authorization':'Bearer '+device}
    rh={'Authorization':'Bearer '+real_device}
    check('human session cannot impersonate device',lambda:admin.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[e]},expected=401))
    r=anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[e]},headers=h);assert r['committed'] and sql('SELECT COUNT(*) FROM events').strip()=='1'
    check('ACK sent after durable MySQL commit',lambda:bool(r['committed']))
    check('replay is idempotent',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[e]},headers=h));assert sql('SELECT COUNT(*) FROM events').strip()=='1'
    conflict=copy.deepcopy(e);conflict['type']='NORMAL'
    check('same identity different content is conflict',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[conflict]},expected=409,headers=h))
    new=copy.deepcopy(e);new['id']='rollback-me'
    check('entire batch rolls back on conflict',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[new,conflict]},expected=409,headers=h));assert sql('SELECT COUNT(*) FROM events').strip()=='1'
    bad=copy.deepcopy(e);bad['id']='other';bad['nodeId']='2'
    check('unprovisioned device node rejected',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[bad]},expected=403,headers=h))
    bad=copy.deepcopy(e);bad['origin']='REAL'
    check('simulated device cannot claim real origin',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[bad]},expected=403,headers=h))
    real=admin.call('/api/v1/events?sectorId=S01');assert real['items']==[]
    history=admin.call('/api/v1/events?sectorId=S01&origin=SIMULATED');assert len(history['items'])==1 and isinstance(history['items'][0]['storageId'],str)
    check('REAL and SIMULATED histories isolated',lambda:bool(history))
    incidents=admin.call('/api/v1/incidents?sectorId=S01&origin=SIMULATED')
    incident=incidents['items'][0]
    check('anomaly event appears as a pending incident',lambda:assert_true(incident['status']=='PENDING' and incident['storageId']==history['items'][0]['storageId'],incident))
    update={'status':'ACKNOWLEDGED','assigneeId':uid,'note':'Revisar el montaje del sensor.'}
    admin.call('/api/v1/incidents/'+incident['storageId'],'PATCH',update)
    admin.call('/api/v1/incidents/'+incident['storageId'],'PATCH',{'status':'IN_PROGRESS','note':'Inspección solicitada.'})
    tracked=admin.call('/api/v1/incidents?sectorId=S01&origin=SIMULATED&status=IN_PROGRESS')
    check('incident status, assignment and sector account are saved',lambda:assert_true(tracked['total']==1 and tracked['items'][0]['assigneeId']==uid,tracked))
    activity=admin.call('/api/v1/incidents/'+incident['storageId']+'/activity?sectorId=S01')
    check('incident timeline records origin and each update',lambda:assert_true(len(activity['items'])==3 and activity['items'][1]['note']==update['note'],activity))
    today=datetime.datetime.now(datetime.timezone.utc).date().isoformat()
    filtered_audit=admin.call(f'/api/v1/audit?sectorId=S01&action=INCIDENT_UPDATE&actorId=1&from={today}&to={today}&limit=1')
    assert filtered_audit['total']==2 and filtered_audit['nextCursor']
    next_audit=admin.call(f'/api/v1/audit?sectorId=S01&action=INCIDENT_UPDATE&actorId=1&from={today}&to={today}&limit=1&cursor='+filtered_audit['nextCursor'])
    check('audit filters by account, action and date with working pagination',lambda:assert_true(len(filtered_audit['items'])==len(next_audit['items'])==1 and not next_audit['nextCursor'],(filtered_audit,next_audit)))
    check('incident updates are written to the audit log',lambda:assert_audit(admin.call('/api/v1/audit?sectorId=S01&action=INCIDENT_UPDATE'),'INCIDENT_UPDATE'))
    check('incident data cannot be read outside the authorized sector',lambda:admin.call('/api/v1/incidents?sectorId=S02',expected=403))
    check('incident assignee must be an active account in the sector',lambda:admin.call('/api/v1/incidents/'+incident['storageId'],'PATCH',{'assigneeId':'999999'},expected=400))
    csv=admin.call('/api/v1/export/events.csv?sectorId=S01&origin=SIMULATED');assert 'SIMULATED' in csv and '-17.39779' in csv and "'-17.39779" not in csv and 'UNSYNCED' in csv
    check('CSV preserves units, origin, time quality and negative numeric coordinates',lambda:bool(csv))
    future=copy.deepcopy(e);future.update({'id':'evt-future','sequence':2,'type':'FUTURO_ESTADO_V2'})
    check('version 1 accepts bounded future event values',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[future]},headers=h))
    invalid_future=copy.deepcopy(future);invalid_future.update({'id':'evt-untrusted','type':'<script>alert(1)</script>'})
    check('event ingestion rejects arbitrary unknown type strings',lambda:anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[invalid_future]},expected=400,headers=h))
    future_history=admin.call('/api/v1/events?sectorId=S01&origin=SIMULATED&type=FUTURO_ESTADO_V2')
    check('event history filters a bounded future type',lambda:assert_count(future_history,1))
    summary={'nodeId':'1','nodeBootId':'test-boot','sequence':10,'origin':'SIMULATED','drill':False,'receivedAtGatewayUptimeMs':300,'valid':True,'accelerationG':{'x':.1,'y':0,'z':1}}
    check('telemetry summaries committed',lambda:anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[summary]},headers=h))
    check('summaries replay without duplication',lambda:anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[summary]},headers=h));assert sql('SELECT COUNT(*) FROM telemetry_summaries').strip()=='1'
    alert_summary={'nodeId':'1','nodeBootId':'test-boot','sequence':11,'origin':'REAL','drill':False,'receivedAtGatewayUptimeMs':300,'valid':True,'accelerationG':{'x':.1,'y':0,'z':1},'detectionState':'ALERTA','link':True,'sensorOK':True,'referenceReady':True}
    check('authoritative alert transition emits outbox and delivery',lambda:anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[alert_summary]},headers=rh))
    public_status=anonymous.call('/api/public/status')
    check('public status reports a fresh telemetry source without node details',lambda:assert_true(
        public_status['estado']=='ALERTA' and public_status['source']=='TELEMETRY'
        and public_status['ageMs'] is not None and public_status['receivedAtUtc']
        and 'nodeId' not in public_status and 'sectorId' not in public_status,
        public_status))
    assert sql("SELECT estado FROM push_state WHERE id=1").strip()=='ALERTA'
    assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='ALERTA'").strip()=='1'
    assert sql("SELECT COUNT(*) FROM push_deliveries").strip()=='1'
    future_summary=copy.deepcopy(alert_summary);future_summary.update({'sequence':12,'detectionState':'FUTURO_ESTADO'})
    anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[future_summary]},headers=rh)
    check('unknown future state remains unknown on the public projection',lambda:assert_public_status(anonymous.call('/api/public/status'),'DESCONOCIDO'))
    state_with_location=regular.call('/api/v1/state')
    assert state_with_location['nodes'][0]['configuredLocation']['latitude']==-17.4
    check('authenticated authorized state includes configured node location',lambda:bool(state_with_location))
    check('public state still excludes configured coordinates',lambda:assert_public(anonymous.call('/api/v1/public/state')))
    check('replayed alert summary does not duplicate push',lambda:anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[alert_summary]},headers=rh));assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='ALERTA'").strip()=='1'
    normal_summary=copy.deepcopy(alert_summary);normal_summary['sequence']=13;normal_summary['detectionState']='NORMAL'
    check('authoritative normal transition emits one normal push',lambda:anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[normal_summary]},headers=rh))
    assert sql("SELECT estado FROM push_state WHERE id=1").strip()=='NORMAL'
    assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='NORMAL' AND source='SUMMARY'").strip()=='1'
    check('manual alert activation requires fresh credentials',lambda:admin.call('/api/v1/manual-alert','POST',{'action':'ACTIVAR','sectorId':'S01'},expected=400))
    check('manual alert rejects incorrect fresh credentials',lambda:admin.call('/api/v1/manual-alert','POST',{'action':'ACTIVAR','sectorId':'S01','currentPassword':'wrong-password'},expected=403))
    manual_on={'action':'ACTIVAR','sectorId':'S01','mode':'MANUAL','currentPassword':adminpass}
    check('manual alert activation emits a manual transition',lambda:admin.call('/api/v1/manual-alert','POST',manual_on))
    check('repeated manual activation is idempotent',lambda:assert_unchanged(admin.call('/api/v1/manual-alert','POST',manual_on)))
    assert sql("SELECT estado FROM push_state WHERE id=1").strip()=='ALERTA'
    assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='ALERTA' AND `manual`=1 AND source='MANUAL'").strip()=='1'
    current=copy.deepcopy(normal_summary);current['sequence']=14
    check('manual alert dominates fresh normal telemetry',lambda:anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[current]},headers=rh));assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='ALERTA'").strip()=='2'
    sql("UPDATE telemetry_summaries SET ingested_at=UTC_TIMESTAMP(3) WHERE node_boot_id='test-boot' AND sequence=14")
    manual_off={'action':'FINALIZAR','sectorId':'S01','mode':'MANUAL','currentPassword':adminpass}
    check('manual alert finalization emits one normal transition',lambda:admin.call('/api/v1/manual-alert','POST',manual_off))
    assert sql("SELECT estado FROM push_state WHERE id=1").strip()=='NORMAL'
    assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='NORMAL' AND source='MANUAL'").strip()=='1'
    assert sql("SELECT COUNT(*) FROM push_outbox WHERE estado='NORMAL'").strip()=='2'
    historical={'id':'auto-historical','nodeId':'1','nodeBootId':'auto-boot','sequence':20,'type':'ANOMALIA','origin':'REAL','drill':False,'receivedAtGatewayUptimeMs':200,'freshness':'HISTORICAL','locationSnapshot':None,'profileId':None,'timeSource':'UNSYNCED','utc':None}
    anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[historical]},headers=rh)
    auto_summary={'nodeId':'1','nodeBootId':'auto-boot','sequence':20,'origin':'REAL','drill':False,'receivedAtGatewayUptimeMs':300,'valid':True,'accelerationG':{'x':.1,'y':0,'z':1},'detectionState':'ALERTA','link':True,'sensorOK':True,'referenceReady':True}
    anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[auto_summary]},headers=rh)
    historical_id=sql("SELECT id FROM events WHERE event_id='auto-historical'").strip()
    historical_auto={'action':'ACTIVAR','sectorId':'S01','mode':'AUTOMATIC','nodeId':'1','eventStorageId':historical_id,'eventId':'auto-historical'}
    check('automatic activation rejects a historical event',lambda:admin.call('/api/v1/manual-alert','POST',historical_auto,expected=409))
    current_event=dict(historical,id='auto-current',sequence=21,freshness='CURRENT')
    anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[current_event]},headers=rh)
    auto_summary['sequence']=21
    anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[auto_summary]},headers=rh)
    current_id=sql("SELECT id FROM events WHERE event_id='auto-current'").strip()
    stale_body={'action':'ACTIVAR','sectorId':'S01','mode':'AUTOMATIC','nodeId':'1','eventStorageId':current_id,'eventId':'auto-current'}
    later_sensor_event=dict(historical,id='sensor-down',sequence=22,type='SENSOR_CAIDO',freshness='CURRENT')
    anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[later_sensor_event]},headers=rh)
    check('automatic activation rejects a later sensor event even with a fresh anomaly summary',lambda:admin.call('/api/v1/manual-alert','POST',stale_body,expected=409))
    current_event=dict(historical,id='auto-current-2',sequence=23,freshness='CURRENT')
    anonymous.call('/internal/v1/ingest/events','POST',{'schemaVersion':1,'items':[current_event]},headers=rh)
    auto_summary['sequence']=23
    anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[auto_summary]},headers=rh)
    current_id=sql("SELECT id FROM events WHERE event_id='auto-current-2'").strip()
    auto_body={'action':'ACTIVAR','sectorId':'S01','mode':'AUTOMATIC','nodeId':'1','eventStorageId':current_id,'eventId':'auto-current-2'}
    disconnected=dict(auto_summary,sequence=24,link=False)
    anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[disconnected]},headers=rh)
    check('automatic activation rejects a lost link',lambda:admin.call('/api/v1/manual-alert','POST',auto_body,expected=409))
    auto_summary['sequence']=25
    anonymous.call('/internal/v1/ingest/summaries','POST',{'schemaVersion':1,'items':[auto_summary]},headers=rh)
    check('automatic activation requires no password but revalidates the live event',lambda:admin.call('/api/v1/manual-alert','POST',auto_body))
    check('automatic activation duplicate is idempotent',lambda:assert_unchanged(admin.call('/api/v1/manual-alert','POST',auto_body)))
    check('automatic transition is audited',lambda:assert_audit(admin.call('/api/v1/audit?sectorId=S01'),'AUTOMATIC_ALERT_CONFIRM'))
    manual_off={'action':'FINALIZAR','sectorId':'S01','mode':'MANUAL','currentPassword':adminpass}
    admin.call('/api/v1/manual-alert','POST',manual_off)
    revoked=admin.call('/api/v1/users/'+uid+'/sessions','DELETE')
    check('administrator can revoke all sessions for a scoped account',lambda:assert_true(revoked['revoked']==1 and not revoked['selfRevoked'],revoked))
    check('revoked account session is rejected immediately',lambda:regular.call('/api/v1/state',expected=401))
    regular.login("operator' OR 1=1 --",userpass)
    check('permission change revokes existing sessions',lambda:admin.call('/api/v1/users/'+uid,'PATCH',{'active':False}))
    check('revoked session immediately rejected',lambda:regular.call('/api/v1/state',expected=401))
    # Isolated DB stop cannot affect the main development stack.
    cmd(['stop','db'])
    try:
        check('MySQL outage fails closed for privileged routes',lambda:admin.call('/api/v1/users',expected=503))
        check('public contingency survives MySQL outage',lambda:assert_outage(anonymous.call('/api/v1/public/state')))
    finally:cmd(['up','-d','--wait','db'])
    check('confirmed events survive restart',lambda:assert_count(admin.call('/api/v1/events?sectorId=S01&origin=SIMULATED'),2))
    # Backup and restore into a separate database; no restore into live data.
    dump=cmd(['exec','-T','db','sh','-c','MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -uroot --single-transaction --no-tablespaces "$MYSQL_DATABASE"'])
    sql('CREATE DATABASE IF NOT EXISTS sismoalert_restore;')
    cmd(['exec','-T','db','sh','-c','MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot sismoalert_restore'],dump)
    assert sql('SELECT COUNT(*) FROM sismoalert_restore.events;').strip()==sql('SELECT COUNT(*) FROM events;').strip()
    assert sql('SELECT content_hash FROM events;')==sql('SELECT content_hash FROM sismoalert_restore.events;')
    check('backup restored to isolated schema with matching event hash',lambda:True)
    sql('DROP DATABASE sismoalert_restore;')
    second=admin.call('/api/v1/users','POST',{'username':'admin-two','password':userpass,'role':'ADMINISTRADOR','sectors':['S01']},expected=201)['id'];a2=Client();a2.login('admin-two',userpass)
    def degrade(client,id):
        try:client.call('/api/v1/users/'+id,'PATCH',{'role':'USUARIO'});return 200
        except AssertionError as err:return err.args[0][1]
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        results=list(pool.map(lambda args:degrade(*args),[(admin,'1'),(a2,second)]))
    assert sorted(results)==[200,409],results
    assert sql("SELECT COUNT(*) FROM users WHERE role='ADMINISTRADOR' AND active=1").strip()=='1'
    check('concurrent demotions retain one active administrator',lambda:True)
    worker=cmd(['exec','-T','app','php','/app/backend/tests/push_worker_test.php'])
    assert 'push worker checks passed' in worker
    check('push worker retries, idempotency and invalid-token cleanup',lambda:True)
    # Create no persistent published credentials. UI tests use separate public fixtures.
    for i in range(12):
        try:anonymous.call('/api/v1/session','POST',{'username':'invalid','password':'incorrect'},expected=401)
        except AssertionError as err:
            assert err.args[0][1]==429;break
    else:raise AssertionError('rate limiter did not activate')
    check('login brute force rate limited',lambda:True)
    print(f'{passed} integration checks passed. TLS verified using the local CA; MySQL 8.4.7.',flush=True)

def assert_public(s):
    assert s['nodes']==[] and s['gateway'] is None and 'users' not in s and 'latitude' not in json.dumps(s)

def assert_public_status(s, expected):
    assert s['estado']==expected

def assert_audit(page, action):
    assert any(item['action']==action for item in page['items'])

def assert_unchanged(response):
    assert response.get('unchanged') is True

def assert_outage(s):assert s['services']['database']=='UNAVAILABLE' and s['nodes']==[]
def assert_count(s,n):assert len(s['items'])==n
if __name__=='__main__':main()
