import {Api, Poller} from './api/client.js';
import {validateSnapshot, deriveState, labels, Timeline, validLocation, locationRadius} from './domain/state.js';
import {EventStore, eligibleAutoActivation} from './domain/events.js';
import {startDeadlineCountdown} from './domain/countdown.js';
import {drawChart, drawChangeChart} from './ui/chart.js';
import {LocalMap} from './ui/map.js';
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)];
const text=(id,value)=>$(id).textContent=value;
const api=new Api();
let user=null,snapshot=null,receivedAt=0,receiver=false,demo=null,demoAllowed=false,paused=false,pauseAt=0,timeline=new Timeline(),events=new EventStore(),configVersion=0,historyCursor='0',nextCursor=null,auditCursor='0',auditNext=null,incidentCursor='',incidentNext=null,incidentUsers=[],incidentItems=[],incidentSelectedId=null,lastError='',previousGateway=null,nodeLocations=new Map(),nodeLocationVersion=0;
let telemetryCursor='',commState=null,anomalyShown=false,anomalyNormalTicks=0;
const dialogQueue=[];let dialogCurrent=null,dialogCountdown=null,dialogGeneration=0,dialogRestoreFocus=null,credentialRestoreFocus=null;
const map=new LocalMap($('#map'),$('#map-message'),$('#map-attribution'));map.load();
function feedback(message,error=true){const box=$('#feedback');box.textContent=message;box.hidden=!message;box.classList.toggle('error',error);}
function cancelDialogs(){
  dialogGeneration++;dialogCountdown?.cancel();dialogCountdown=null;dialogQueue.length=0;dialogCurrent=null;
  $('#dialog-backdrop').hidden=true;dialogRestoreFocus=null;
}
function closeManualConfirmation(){
  $('#credential-backdrop').hidden=true;$('#manual-confirm-form').reset();
  credentialRestoreFocus?.focus?.();credentialRestoreFocus=null;
}
// Puerta de autenticación: sin sesión válida el navegador solo ve el login.
// La clase 'unauthenticated' la aplica/retira el CSS de web/styles/app.css.
function applyAuthGate(){
  const authed=!!user;
  document.body.classList.toggle('unauthenticated',!authed);
  if(!authed){
    poller.stop();
    cancelDialogs();closeManualConfirmation();
    if(!demo){snapshot=null;receiver=false;timeline=new Timeline();events=new EventStore();renderEvents();}
  }
  return authed;
}
function empty(el,title,detail){const box=document.createElement('div');box.className='empty-events';const strong=document.createElement('strong');strong.textContent=title;box.append(strong,document.createTextNode(detail));el.replaceChildren(box);}
function clearPrivate(){user=null;api.csrf=null;telemetryCursor='';commState=null;anomalyShown=false;anomalyNormalTicks=0;incidentSelectedId=null;incidentUsers=[];incidentItems=[];cancelDialogs();closeManualConfirmation();nodeLocations.clear();if(!demo){snapshot=null;receiver=false;timeline=new Timeline();events=new EventStore();renderEvents();}for(const id of ['#users-list','#history-results','#history-summary','#diagnostic-output','#audit-results','#audit-summary','#incident-results','#incident-activity','#published-notices'])$(id).replaceChildren();$('#incident-detail').hidden=true;$('#config-form').reset();$('#node-location-form').reset();$('#node-location-node').replaceChildren();configVersion=0;nodeLocationVersion=0;updateAccount();}
async function request(path,options){try{return await api.request(path,options)}catch(e){if(e.status===401){clearPrivate();applyAuthGate();if(location.hash.slice(2)!=='cuenta')location.hash='/cuenta';}throw e;}}
function updateAccount(){
  $$('[data-admin]').forEach(el=>el.hidden=user?.role!=='ADMINISTRADOR');
  text('#account-button',user?user.username+' →':'Acceder →');
  text('#account-title',user?'Tu cuenta':'Iniciar sesión');
  $('#login-form').hidden=!!user;$('#profile-card').hidden=!user;
  if(user){text('#profile-name',user.username);text('#profile-role',`${user.role} · Sectores: ${user.sectors.join(', ')}`);}
  $$('.sector-select').forEach(select=>{const old=select.value;select.replaceChildren(...(user?.sectors??[]).map(s=>{const o=document.createElement('option');o.value=s;o.textContent=s;return o}));if(user?.sectors.includes(old))select.value=old;});
}
function eventRows(el,items){
  if(!items.length){empty(el,'Sin avisos registrados','Los eventos recibidos aparecerán aquí. La ausencia de avisos no acredita seguridad.');return;}
  const rows=items.map(e=>{const row=document.createElement('div');row.className='event-row';const mark=document.createElement('span');mark.className='event-mark';mark.textContent=e.type==='ANOMALIA'?'!':'↻';mark.setAttribute('aria-hidden','true');const body=document.createElement('div'),title=document.createElement('strong'),detail=document.createElement('p'),time=document.createElement('small');title.textContent=labels[e.type]??(e.type?.startsWith('FUTURO_')?'Tipo de evento futuro no reconocido':e.type);detail.textContent=`Nodo ${e.nodeId} · ${e.origin==='SIMULATED'?'SIMULADO':'REAL'} · ${e.drill?'SIMULACRO · ':''}${e.freshness==='CURRENT'?'vigencia al recibir':'histórico / vigencia desconocida'} · ${e.storageId?'Persistido en MySQL':'Aviso visual de esta sesión'}`;time.textContent=e.ingestedAt?`Recepción del servidor: ${formatDateTime(e.ingestedAt)}`:`Observado en esta sesión: ${formatDateTime(e.observedAtUtc)}`;body.append(title,detail);row.append(mark,body,time);return row;});el.replaceChildren(...rows);
}
function renderEvents(){eventRows($('#recent-events'),events.items.slice(0,3));eventRows($('#all-events'),events.items);text('#event-count',String(events.items.length));}
const dateTimeFormat=new Intl.DateTimeFormat('es-BO',{dateStyle:'short',timeStyle:'medium',timeZone:'America/La_Paz'});
const formatDateTime=iso=>{const d=new Date(iso);return Number.isNaN(d.getTime())?'—':dateTimeFormat.format(d);};
const SERIAL_TONES={'RECIBIENDO TELEMETRÍA':'ok','CONECTADO':'busy','SIN DATOS':'warn','SIN DISPOSITIVO':'neutral','ERROR DE COMUNICACIÓN':'bad'};
function serialInfo(){
  if(demo) return {status:'SIN DISPOSITIVO',detail:'Modo simulación · sin hardware conectado.',port:null,source:'SERIAL',tone:'neutral'};
  const s=snapshot?.serialConnection;
  if(!s?.status) return {status:'SIN DISPOSITIVO',detail:'Sin reporte del colector serial.',port:null,source:'SERIAL',tone:'neutral'};
  const stale=Number.isFinite(s.ageMs)&&s.ageMs>15000;
  // El colector solo publica cuando cambia el estado del enlace. Un latido viejo no
  // significa desconexión si la telemetría del nodo sigue llegando por ese enlace.
  const rxAge=snapshot?.nodes?.[0]?.lastRxAgeMs;
  const telemetryLive=Number.isFinite(rxAge)&&rxAge<3000;
  const status=stale&&!telemetryLive?'SIN DATOS':s.status;
  const detail=stale&&telemetryLive
    ? `Telemetría activa; último reporte del colector hace ${Math.round(s.ageMs/1000)} s.`
    : stale?`Sin reporte del colector serial desde hace ${Math.round(s.ageMs/1000)} s.`:(s.detail||'');
  return {status,detail,port:s.port,source:s.source||'SERIAL',tone:SERIAL_TONES[status]||'neutral'};
}
const RECEPTOR_NOTES={
  NORMAL:'Sensor estable; sin vibración fuera del umbral configurado.',
  REFERENCIA:'Calibrando o sin referencia válida aún.',
  ALERTA:'Vibración por encima del umbral de entrada de 0,12 g.',
  ERROR_SENSOR:'Falla reportada por el MPU6050 del emisor.',
  SIN_ENLACE:'Sin datos vigentes del emisor o sin telemetría.',
  DESCONOCIDO:'Estado del sistema no reconocido o no disponible.',
};
function receptorState(){
  const state=deriveState(snapshot,receivedAt,performance.now(),receiver);
  if(state.detection==='DESCONOCIDO'||state.sensor==='DESCONOCIDO'||state.link==='DESCONOCIDO') return 'DESCONOCIDO';
  if(!state.node||state.link==='SIN_ENLACE') return 'SIN_ENLACE';
  if(state.sensor==='ERROR_SENSOR') return 'ERROR_SENSOR';
  if(['CALIBRANDO','PERFIL_NO_VALIDO'].includes(state.detection)) return 'REFERENCIA';
  if(state.detection==='ANOMALIA') return 'ALERTA';
  if(state.detection==='NORMAL') return 'NORMAL';
  return 'SIN_ENLACE';
}
function applySnapshot(data){
  validateSnapshot(data);
  if(data.dataOrigin!== (demo?'SIMULATED':'REAL'))throw new Error('Origen de datos inesperado; no se mezclaron las lecturas.');
  const newBoot=data.gateway?.bootId;
  const reconnect=!receiver;
  const sameBoot=snapshot?.gateway?.bootId===newBoot && snapshot?.nodes?.[0]?.bootId===data.nodes[0]?.bootId;
  if(sameBoot && data.nodes[0] && snapshot?.nodes?.[0] && data.nodes[0].sequence<snapshot.nodes[0].sequence)throw new Error('Secuencia atrasada; esperando datos coherentes.');
  snapshot=data;receivedAt=performance.now();receiver=demo?true:data.receiverConnection!=='NO_DISPONIBLE';lastError='';
  if(!demo){demoAllowed=data.demoEnabled??demoAllowed;$('#enter-demo').hidden=!demoAllowed;$('#simulation-nav').hidden=!demoAllowed;}
  const state=deriveState(snapshot,receivedAt,receivedAt,receiver);
  const reboot=previousGateway && previousGateway!==newBoot;previousGateway=newBoot;
  if(!paused)timeline.add(snapshot,state,receivedAt);
  for(const e of (data.events??[]).slice(0,100))events.add(e,receivedAt,!reconnect&&!reboot&&state.detection==='ANOMALIA');
  const notices=(data.notices??[]).slice(0,20).map(n=>{const p=document.createElement('p');p.textContent=`${n.sectorId}: ${n.text}`;return p;});$('#published-notices').replaceChildren(...notices);
  renderEvents();render();
}
// --- Avisos emergentes -------------------------------------------------------
function queueDialog(config){dialogQueue.push(config);pumpDialog();}
function pumpDialog(){
  if(dialogCurrent||!dialogQueue.length)return;
  dialogCurrent=dialogQueue.shift();
  const d=dialogCurrent;
  $('#dialog-eyebrow').textContent=d.eyebrow||'AVISO';
  $('#dialog-title').textContent=d.title||'';
  $('#dialog-message').textContent=d.message||'';
  const primary=$('#dialog-primary'),secondary=$('#dialog-secondary'),close=$('#dialog-close');
  primary.hidden=!d.primaryLabel;secondary.hidden=!d.secondaryLabel;close.hidden=!d.closeLabel;
  primary.textContent=d.primaryLabel||'';secondary.textContent=d.secondaryLabel||'';close.textContent=d.closeLabel||'Entendido';
  const counted=Number.isFinite(d.seconds)&&d.seconds>0;
  $('#dialog-countdown').hidden=!counted;
  $('#dialog-countdown-value').textContent=counted?String(d.seconds):'';
  dialogRestoreFocus=document.activeElement;
  $('#dialog-backdrop').hidden=false;
  (primary.hidden?secondary:primary).focus();
  if(counted){
    const generation=++dialogGeneration;
    dialogCountdown=startDeadlineCountdown({seconds:d.seconds,onTick:remaining=>$('#dialog-countdown-value').textContent=String(remaining),
      onExpire:()=>{if(dialogCurrent===d&&dialogGeneration===generation)finishDialog('timeout');}});
  }
}
function finishDialog(action){
  if(!dialogCurrent)return;
  const d=dialogCurrent;
  dialogCountdown?.cancel();dialogCountdown=null;dialogGeneration++;dialogCurrent=null;
  $('#dialog-backdrop').hidden=true;
  dialogRestoreFocus?.focus?.();dialogRestoreFocus=null;
  if(action==='primary')d.onPrimary?.();
  else if(action==='secondary')d.onSecondary?.();
  else if(action==='close')d.onClose?.();
  else if(action==='timeout')d.onTimeout?.();
  pumpDialog();
}
$('#dialog-primary').addEventListener('click',()=>finishDialog('primary'));
$('#dialog-secondary').addEventListener('click',()=>finishDialog('secondary'));
$('#dialog-close').addEventListener('click',()=>finishDialog('close'));
document.addEventListener('keydown',e=>{
  if(e.key==='Escape'){
    if(!$('#credential-backdrop').hidden){closeManualConfirmation();return;}
    if(dialogCurrent){finishDialog('close');return;}
  }
  if(e.key==='Tab'&&!$('#credential-backdrop').hidden){
    const controls=$$('#manual-confirm-form input:not([disabled]),#manual-confirm-form button:not([disabled])');
    const first=controls[0],last=controls.at(-1);
    if(e.shiftKey&&document.activeElement===first){e.preventDefault();last.focus();}
    else if(!e.shiftKey&&document.activeElement===last){e.preventDefault();first.focus();}
  }
});
async function activateGeneralAlert(auto=false,event=null){
  try{
    if(auto) await setManualAlert('ACTIVAR',{mode:'AUTOMATIC',event});
    else openManualConfirmation('ACTIVAR');
    if(auto)feedback('Anomalía REAL vigente: alerta general activada tras completar los 10 s sin respuesta.',false);
  }catch(e){feedback('No se pudo activar la alerta general: '+e.message);}
}
function queueAnomalyDialog(nodeId,event){
  queueDialog({eyebrow:'VIBRACIÓN DETECTADA',title:`Vibración detectada del Nodo ${nodeId}, ¿activar alarmas?`,
    message:'Si no eliges una opción en 10 segundos, la alerta general se activará automáticamente si la anomalía REAL sigue vigente. La señalización autónoma del ESP32 no depende de este contador.',
    seconds:10,primaryLabel:'Activar manualmente…',secondaryLabel:'Esperar',closeLabel:'Cancelar',anomalyEvent:event,
    onPrimary:()=>activateGeneralAlert(false),onTimeout:()=>activateGeneralAlert(true,event)});
}
function queueCommDialog(title,message){queueDialog({eyebrow:'ESTADO DE COMUNICACIÓN',title,message,closeLabel:'Entendido'});}
function monitorAnomaly(state){
  if(demo||!user||user.role!=='ADMINISTRADOR'||location.hash!=='#/panel')return;
  const anomalous=state.detection==='ANOMALIA';
  const event=events.active;
  const eligible=eligibleAutoActivation(event,state,{receiverAvailable:receiver,role:user.role,isPanel:location.hash==='#/panel'});
  if(!eligible&&dialogCurrent?.anomalyEvent)cancelDialogs();
  if(eligible&&!anomalyShown){
    anomalyShown=true;anomalyNormalTicks=0;
    queueAnomalyDialog(state.node?.id??event.nodeId,event);
  }else if(!anomalous){
    anomalyNormalTicks++;
    if(anomalyNormalTicks>=4){anomalyShown=false;anomalyNormalTicks=0;}
  }else anomalyNormalTicks=0;
}
function monitorComms(state){
  if(demo||!user)return;
  const live=snapshot?.nodes?.length>0;
  const serial=serialInfo().status,link=state.link,sensor=state.sensor;
  if(commState===null){if(live)commState={serial,link,sensor};return;}
  const bad=['SIN DISPOSITIVO','SIN DATOS','ERROR DE COMUNICACIÓN'];
  if(serial!==commState.serial){
    if(serial==='ERROR DE COMUNICACIÓN')queueCommDialog('Error de comunicación','El enlace serial con el receptor reporta errores. Revisa el cable USB y el puerto COM6.');
    else if(bad.includes(serial))queueCommDialog('Receptor desconectado, requiere revisión',`El dashboard dejó de recibir el enlace serial (${serial}). Revisa la conexión USB del receptor.`);
    else if(['RECIBIENDO TELEMETRÍA','CONECTADO'].includes(serial)&&bad.includes(commState.serial))queueCommDialog('Receptor reconectado','El enlace serial volvió a recibir telemetría.');
  }
  const receiving=['RECIBIENDO TELEMETRÍA','CONECTADO'].includes(serial);
  if(link!==commState.link&&receiving){
    if(link==='SIN_ENLACE')queueCommDialog('Emisor desconectado, requiere revisión','El receptor no recibe datos del emisor. Revisa la alimentación y el enlace ESP-NOW.');
    else if(link==='VIGENTE'&&commState.link==='SIN_ENLACE')queueCommDialog('Emisor reconectado','El receptor vuelve a recibir telemetría del emisor.');
  }
  if(sensor!==commState.sensor){
    if(sensor==='ERROR_SENSOR')queueCommDialog('Sensor con fallo, requiere revisión','El MPU6050 reporta error de lectura. La detección está suspendida.');
    else if(sensor==='OK'&&commState.sensor==='ERROR_SENSOR')queueCommDialog('Sensor recuperado','El sensor vuelve a reportar lecturas válidas.');
  }
  commState={serial,link,sensor};
}
// --- Telemetría de alta frecuencia ------------------------------------------
function applyTelemetry(batch,initial=false){
  if(!batch?.items?.length||!snapshot?.nodes?.length)return;
  const n=snapshot.nodes[0];
  const key=`${snapshot.dataOrigin}/${snapshot.gateway?.bootId}/${n.id}/${n.bootId}`;
  if(initial){timeline.points=[];timeline.sequence=null;timeline.key=key;}
  const now=performance.now();
  const times=batch.items.map(i=>Date.parse(i.ingestedAt)).filter(Number.isFinite);
  const ref=times.length?Math.max(...times):Date.now();
  for(const item of batch.items){
    if(item.nodeId!==undefined&&String(item.nodeId)!==String(n.id))continue;
    const t=Date.parse(item.ingestedAt);
    if(!Number.isFinite(t))continue;
    const at=now-Math.max(0,ref-t);
    if(now-at>59000)continue;
    const axes=item.valid&&item.axes?{x:item.axes.x,y:item.axes.y,z:item.axes.z}:null;
    timeline.addSample(at,axes,item.change,item.sequence,key);
  }
}
async function fetchLive(signal){
  if(demo)return {state:demo.snapshot(),tele:null};
  const stateRequest=request(user?'/api/v1/state':'/api/v1/public/state',{signal});
  const teleRequest=user?request('/api/v1/telemetry?after='+encodeURIComponent(telemetryCursor),{signal})
    .then(t=>{telemetryCursor=t.nextCursor||telemetryCursor;return t;})
    .catch(e=>{if(e.status===401)throw e;return null;}):Promise.resolve(null);
  const [state,tele]=await Promise.all([stateRequest,teleRequest]);
  return {state,tele};
}
function applyLive({state,tele}){
  if(tele?.initial){applySnapshot(state);applyTelemetry(tele,true);render();}
  else {applyTelemetry(tele,false);applySnapshot(state);}
}
const poller=new Poller(fetchLive,applyLive,e=>{receiver=false;lastError=e.name==='AbortError'?'Tiempo de respuesta agotado':e.message;if(dialogCurrent?.anomalyEvent||dialogQueue.some(d=>d.anomalyEvent)){cancelDialogs();events.clearActive();anomalyShown=false;anomalyNormalTicks=0;}timeline.gap(performance.now());render();});
function render(){
  const now=performance.now(),state=deriveState(snapshot,receivedAt,now,receiver),n=state.node;
  if(!state.axes&&!paused)timeline.gap(now);timeline.trim(paused?pauseAt:now);
  monitorAnomaly(state);monitorComms(state);
  text('#receiver-label',demo?'Receptor simulado':n?(state.link==='SIN_ENLACE'?'Receptor sin enlace reciente':'Receptor ESP32 · telemetría recibida'):snapshot?.services?.database==='AVAILABLE'?'Esperando primera lectura del ESP32':'Servicio local no disponible');
  text('#last-update',snapshot?.nodes?.length?lastError||'Lectura real recibida · vigencia supervisada':lastError||'Esperando el primer paquete del ESP32');
  text('#origin-badge',demo?'SIMULACIÓN ACTIVA':n?'REAL':'REAL · SIN DATOS');$('#origin-badge').classList.toggle('simulated',!!demo);
  text('#data-service',demo?'Simulación aislada · datos sintéticos no guardados en MySQL':snapshot?.services?.database==='AVAILABLE'?(n?'Telemetría REAL del ESP32 V3 · API y MySQL locales':'MySQL disponible · esperando primera lectura del ESP32'):`Servicio de datos no disponible${lastError?' · '+lastError:''}. Funciones protegidas suspendidas.`);
  text('#detection-value',labels[state.detection]);$('#detection-value').classList.toggle('danger-text',state.detection==='ANOMALIA');
  text('#detection-description',state.detection==='NORMAL'?'Bajo el criterio configurado; no significa seguridad.':state.sensor==='ERROR_SENSOR'?'Detección suspendida por falla del sensor.':state.link==='SIN_ENLACE'?'Lecturas vencidas. Estado actual desconocido.':n?'La decisión corresponde al emisor.':'Aún no hay una lectura válida.');
  text('#detection-origin',`Origen: ${demo?'SIMULADO':'REAL'}${n?.drill?' · SIMULACRO':''}`);text('#link-value',labels[state.link]);text('#sensor-value',labels[state.sensor]);
  text('#node-label',n?`Nodo ${n.id}${demo?' · simulado':''}`:'Ningún nodo recibido');text('#age-value',state.ageMs===null?'— s':`${(state.ageMs/1000).toFixed(1)} s`);text('#age-description',n?`Vencimiento: ${n.staleAfterMs/1000} s · recepción`:'Desde la última recepción');
  const si=serialInfo();
  for(const el of [$('#serial-badge'),$('#serial-state')]){el.textContent=si.status;el.className='pill '+si.tone;}
  text('#serial-detail',si.detail||'Sin detalle adicional.');
  text('#serial-port',`Puerto: ${si.port||'—'} · fuente: ${si.source==='HTTP'?'WiFi respaldo':'USB serial'}`);
  const manualActive=snapshot?.manualAlert?.active===true;
  const receptor=manualActive?'ALERTA':receptorState();
  text('#receptor-value',receptor);$('#receptor-value').classList.toggle('danger-text',receptor==='ALERTA');
  text('#receptor-description',manualActive?'ALERTA GENERAL activada por el administrador.':RECEPTOR_NOTES[receptor]);
  text('#telemetry-time',n?.receivedAtUtc?formatDateTime(n.receivedAtUtc):'—');
  text('#telemetry-note',n?.receivedAtUtc?'Recepción en la PC · hora Bolivia':'Sin telemetría recibida');
  const rssi=n?.measurement?.rssiDbm,change=n?.measurement?.changeG;
  text('#intensity-value',Number.isFinite(change)?`${change.toFixed(3)} g`:'—');
  text('#intensity-note',`RSSI ${Number.isFinite(rssi)?rssi+' dBm':'—'} · secuencia ${n?n.sequence:'—'} · evento ${n?.diagnostics?.eventNumber??'—'}`);
  text('#rssi',Number.isFinite(rssi)?String(rssi):'—');
  text('#intensity',Number.isFinite(change)?change.toFixed(3):'—');
  const showManual=user?.role==='ADMINISTRADOR'&&!demo;
  $('#manual-alert-bar').hidden=!showManual;
  if(showManual){
    $('#manual-alert-bar').classList.toggle('active',manualActive);
    text('#manual-alert-state',manualActive?`Alerta general ACTIVA${snapshot.manualAlert.updatedAt?' · '+formatDateTime(snapshot.manualAlert.updatedAt):''}. Estado registrado en API e historial; no envía comandos al hardware.`:'Sin alerta manual activa. No controla la señalización física autónoma.');
    $('#manual-alert-on').disabled=manualActive;$('#manual-alert-off').disabled=!manualActive;
  }
  if(manualActive){
    text('#detection-value','ALERTA GENERAL');$('#detection-value').classList.add('danger-text');
    text('#detection-description','Alerta general activada por el administrador; se comporta como una alerta real.');
  }
  for(const axis of ['x','y','z'])text('#axis-'+axis,state.axes?state.axes[axis].toFixed(3):'—');
  const metrics=snapshot?.capabilities?.windowMetrics&&state.axes&&n?.measurement?.windowMs&&n?.calibration?.profileId;
  text('#rms',metrics?`${Number.isFinite(n.measurement.rmsG)?n.measurement.rmsG.toFixed(3):'—'} / ${Number.isFinite(n.measurement.peakG)?n.measurement.peakG.toFixed(3):'—'}`:'— / —');
  const liveSamples=timeline.points.filter(p=>p.axes).length;
  $('#chart-empty').hidden=timeline.points.some(p=>p.axes);text('#chart-status',paused?'PAUSADA':timeline.points.some(p=>p.axes)?`60 s · ${liveSamples} muestras · ${demo?'SIMULADO':'REAL'}`:'Sin muestras');
  drawChart($('#chart'),timeline.points,paused?pauseAt:now);
  const hasChange=timeline.points.some(p=>Number.isFinite(p.change));
  $('#change-empty').hidden=hasChange;
  text('#change-status',paused?'PAUSADA':hasChange?`60 s · ${timeline.points.filter(p=>Number.isFinite(p.change)).length} muestras · ${demo?'SIMULADO':'REAL'}`:'Sin muestras');
  drawChangeChart($('#chart-change'),timeline.points,paused?pauseAt:now);
  const configuredLocation=n?.configuredLocation,loc=configuredLocation??n?.location,locOk=validLocation(loc),radius=locationRadius(loc);
  map.setAlert(receptor==='ALERTA');
  map.setLocation(loc);
  $('#coordinates').classList.toggle('coordinates-error',!locOk);
  text('#location-name',locOk?(demo?'Nodo simulado 1':configuredLocation?'Nodo '+n.id+' · configuración administrativa':'Nodo '+n.id+' · posición publicada'):'Ubicación no válida');
  text('#coordinates',locOk?`${loc.latitude.toFixed(5)}, ${loc.longitude.toFixed(5)}${radius?` · radio ${Math.round(radius)} m`:''}`:'Coordenadas ausentes o fuera de rango en la telemetría.');
  text('#location-note',!locOk?'Sin coordenadas válidas: revisa la emisión del receptor (latitud / longitud).':`${state.link==='SIN_ENLACE'?'Última posición conocida. ':''}Radio de referencia ${radius?Math.round(radius)+' m':'no informado'} · posición configurada, no GPS. ${configuredLocation?'Configuración administrativa v'+configuredLocation.version+'; no aplicada al hardware. ':''}${loc?.physicalInstallationVerified?'Instalación verificada según registro.':'Instalación no verificada.'}`);
  const showAlert=events.active||manualActive;
  $('#active-alert').hidden=!showAlert;
  if(manualActive){text('#alert-title','ALERTA GENERAL ACTIVA');text('#alert-detail','Activada por el administrador. Se registra en el historial y en la API pública de estado. Cerrar solo la oculta en esta pantalla.');}
  else if(events.active){text('#alert-title',state.detection==='ANOMALIA'?'Vibración anómala detectada':'Última anomalía · ya no se acredita vigencia');text('#alert-detail',`Nodo ${events.active.nodeId} · ${events.active.origin==='SIMULATED'?'SIMULADO':'REAL'}. Cerrar no controla el buzzer ni confirma recuperación.`);}
}
const titles={panel:'Vista general',eventos:'Avisos recientes',simulacion:'Simulación',cuenta:'Mi cuenta',diagnostico:'Diagnóstico',incidentes:'Incidentes',historial:'Historial',cuentas:'Cuentas',configuracion:'Configuración',auditoria:'Auditoría',ayuda:'Acerca del sistema'};
async function route(){
  let page=location.hash.slice(2)||'panel';if(!titles[page])page='panel';
  // Sin sesión solo existe la pantalla de login: nunca se renderiza monitoreo.
  if(!user){page='cuenta';$$('[data-view]').forEach(el=>el.hidden=el.dataset.view!=='cuenta');text('#page-title','Iniciar sesión');return;}
  if(page!=='panel'){cancelDialogs();closeManualConfirmation();}
  if(['diagnostico','incidentes','historial','cuentas','configuracion','auditoria'].includes(page)&&user?.role!=='ADMINISTRADOR'){page='cuenta';feedback('Acceso de administrador requerido.');}
  if(page==='simulacion'&&!demoAllowed){page='panel';feedback('La simulación está desactivada en esta instalación.');location.hash='/panel';}
  $$('[data-view]').forEach(el=>el.hidden=el.dataset.view!==page);$$('[data-page]').forEach(el=>el.classList.toggle('active',el.dataset.page===page));text('#page-title',titles[page]);
  try {if(page==='diagnostico'){const [info,live]=await Promise.all([request('/api/v1/info'),request('/api/v1/state')]);text('#diagnostic-output',JSON.stringify({api:info,gateway:live.gateway,nodes:live.nodes},null,2));}if(page==='incidentes'){incidentCursor='';await loadIncidents();}if(page==='cuentas')await loadUsers();if(page==='configuracion')await Promise.all([loadConfig(),loadNodeLocations()]);if(page==='historial')await loadHistory();if(page==='auditoria')await Promise.all([loadAuditActors(),loadAudit()]);if(page==='panel')render();}catch(e){feedback(e.message);}
}
function bind(id,event,handler){$(id).addEventListener(event,async e=>{try{await handler(e)}catch(error){feedback(error.message)}});}
bind('#account-button','click',()=>location.hash='/cuenta');
bind('#login-form','submit',async e=>{e.preventDefault();const body=Object.fromEntries(new FormData(e.target));const r=await request('/api/v1/session',{method:'POST',body});api.csrf=r.csrfToken;user=r.user;e.target.reset();applyAuthGate();updateAccount();feedback('');const before=location.hash;location.hash='/panel';if(before===location.hash)await route();poller.start();});
bind('#logout','click',async()=>{await request('/api/v1/session',{method:'DELETE'});clearPrivate();applyAuthGate();renderEvents();feedback('Sesión cerrada.',false);const before=location.hash;location.hash='/cuenta';if(before===location.hash)await route();});
bind('#password-form','submit',async e=>{e.preventDefault();await request('/api/v1/me/password',{method:'POST',body:Object.fromEntries(new FormData(e.target))});e.target.reset();clearPrivate();feedback('Contraseña actualizada. Vuelva a iniciar sesión.',false);});
bind('#dismiss-alert','click',()=>{events.dismiss();render();});
async function setManualAlert(action,{mode='MANUAL',currentPassword,event}={}){
  const sectorId=mode==='AUTOMATIC'?event?.sectorId:user?.sectors?.[0];
  if(!sectorId||!user?.sectors?.includes(sectorId)) throw new Error('La cuenta no tiene un sector autorizado para esta acción.');
  const body={action,sectorId,mode};
  if(mode==='AUTOMATIC')Object.assign(body,{nodeId:event.nodeId,eventStorageId:event.storageId,eventId:event.id});
  else body.currentPassword=currentPassword;
  await request('/api/v1/manual-alert',{method:'POST',body});
  feedback(mode==='AUTOMATIC'?'Anomalía REAL vigente: alerta general activada automáticamente y registrada.':action==='ACTIVAR'?'Alerta general activada y registrada en el historial.':'Alerta general finalizada y registrada en el historial.',false);
  render();
}
function openManualConfirmation(action){
  if(user?.role!=='ADMINISTRADOR')return;
  const form=$('#manual-confirm-form');form.dataset.action=action;
  text('#credential-title',action==='ACTIVAR'?'Confirmar activación manual':'Confirmar finalización manual');
  text('#credential-description',`${action==='ACTIVAR'?'Activar':'Finalizar'} la alerta general es una acción voluntaria. Reingrese su contraseña actual para continuar.`);
  credentialRestoreFocus=document.activeElement;$('#credential-backdrop').hidden=false;form.elements.currentPassword.focus();
}
bind('#manual-alert-on','click',()=>openManualConfirmation('ACTIVAR'));
bind('#manual-alert-off','click',()=>openManualConfirmation('FINALIZAR'));
bind('#credential-cancel','click',closeManualConfirmation);
bind('#manual-confirm-form','submit',async e=>{
  e.preventDefault();const form=e.currentTarget,button=form.querySelector('button[type="submit"]');
  const action=form.dataset.action,password=form.elements.currentPassword.value;
  if(!action)throw new Error('No hay una acción pendiente de confirmar.');
  button.disabled=true;
  try{await setManualAlert(action,{mode:'MANUAL',currentPassword:password});closeManualConfirmation();}
  finally{form.elements.currentPassword.value='';button.disabled=false;}
});
bind('#pause-chart','click',()=>{paused=!paused;if(paused)pauseAt=performance.now();else timeline.gap(performance.now());text('#pause-chart',paused?'▶':'❚❚');$('#pause-chart').setAttribute('aria-label',paused?'Reanudar gráfica':'Pausar gráfica');render();});
bind('#map-zoom-in','click',()=>map.zoomBy(1.5));bind('#map-zoom-out','click',()=>map.zoomBy(1/1.5));bind('#map-center','click',()=>map.center());
async function switchDemo(on){
  if(on&&!demoAllowed)throw new Error('La simulación está desactivada en esta instalación.');
  poller.stop();
  if(on){const {Demo}=await import('./api/demo.js');demo=new Demo();}else demo=null;
  snapshot=null;previousGateway=null;receiver=false;timeline=new Timeline();events=new EventStore();paused=false;telemetryCursor='';commState=null;anomalyShown=false;anomalyNormalTicks=0;
  cancelDialogs();closeManualConfirmation();
  $('#demo-banner').hidden=!on;$('#demo-scenario').value='normal';$('#simulation-scenario').value='normal';
  $('#simulation-state').textContent=on?'EN EJECUCIÓN':'DETENIDA';
  $('#simulation-state').classList.toggle('running',on);
  $('#simulation-start').disabled=on;$('#simulation-stop').disabled=!on;
  renderEvents();render();poller.start();
}
bind('#enter-demo','click',async()=>{await switchDemo(true);location.hash='/simulacion';});
bind('#simulation-start','click',async()=>{const scenario=$('#simulation-scenario').value;if(!demo)await switchDemo(true);$('#simulation-scenario').value=scenario;demo?.setScenario(scenario);$('#demo-scenario').value=scenario;render();location.hash='/panel';});
bind('#simulation-stop','click',async()=>{await switchDemo(false);location.hash='/simulacion';});
bind('#leave-demo','click',async()=>{await switchDemo(false);location.hash='/panel';});
bind('#demo-scenario','change',e=>{demo?.setScenario(e.target.value);$('#simulation-scenario').value=e.target.value;render();});
bind('#simulation-scenario','change',e=>{demo?.setScenario(e.target.value);$('#demo-scenario').value=e.target.value;render();});
function table(container,headers,rows){
  if(!rows.length){empty(container,'Sin registros','No hay resultados en esta página y alcance.');return;}
  const wrap=document.createElement('div');wrap.className='table-scroll';const t=document.createElement('table'),head=document.createElement('thead'),tr=document.createElement('tr');
  headers.forEach(h=>{const th=document.createElement('th');th.textContent=h;th.scope='col';tr.append(th)});head.append(tr);t.append(head);const b=document.createElement('tbody');rows.forEach(row=>{const r=document.createElement('tr');row.forEach(v=>{const td=document.createElement('td');td.textContent=String(v??'—');r.append(td)});b.append(r)});t.append(b);wrap.append(t);container.replaceChildren(wrap);
}
const INCIDENT_LABELS={PENDING:'Pendiente',ACKNOWLEDGED:'Reconocido',IN_PROGRESS:'En revisión',RESOLVED:'Cerrado'};
function renderIncidentList(items){
  const list=$('#incident-results');
  if(!items.length){empty(list,'No hay incidentes para estos filtros','Solo se listan anomalías persistidas, separadas por origen y sector.');return;}
  const rows=items.map(item=>{
    const row=document.createElement('article');row.className='incident-row'+(item.storageId===incidentSelectedId?' selected':'');
    const copy=document.createElement('div'),title=document.createElement('strong'),meta=document.createElement('p'),badge=document.createElement('span'),button=document.createElement('button');
    title.textContent=`Nodo ${item.nodeId} · ${item.eventId}`;
    meta.textContent=`${formatDateTime(item.ingestedAt)} · ${item.origin==='SIMULATED'?'SIMULADO':'REAL'} · Responsable: ${item.assigneeName||'Sin asignar'}`;
    badge.className='incident-status';badge.textContent=INCIDENT_LABELS[item.status]||item.status;
    button.type='button';button.className='button secondary compact';button.textContent='Gestionar';button.addEventListener('click',()=>selectIncident(item).catch(error=>feedback(error.message)));
    copy.append(title,meta);row.append(copy,badge,button);return row;
  });
  list.replaceChildren(...rows);
}
async function loadIncidentActivity(item){
  const {items}=await request(`/api/v1/incidents/${encodeURIComponent(item.storageId)}/activity?${new URLSearchParams({sectorId:$('#incident-sector').value})}`);
  if(incidentSelectedId!==item.storageId)return;
  const timeline=$('#incident-activity');
  if(!items.length){empty(timeline,'Sin actividad','El incidente todavía no tiene cambios registrados.');return;}
  const actionLabels={INCIDENT_CREATED:'Anomalía recibida',STATUS_CHANGE:'Estado actualizado',ASSIGNMENT_CHANGE:'Responsable actualizado',NOTE:'Nota añadida',UPDATE:'Seguimiento actualizado'};
  timeline.replaceChildren(...items.map(entry=>{
    const row=document.createElement('div');row.className='incident-activity-row';
    const heading=document.createElement('strong'),when=document.createElement('small'),detail=document.createElement('p');
    heading.textContent=`${actionLabels[entry.action]||entry.action} · ${entry.actorName||'Cuenta'}`;
    when.textContent=formatDateTime(entry.createdAt);
    const details=[];
    if(entry.previousStatus&&entry.previousStatus!==entry.status)details.push(`${INCIDENT_LABELS[entry.previousStatus]} → ${INCIDENT_LABELS[entry.status]}`);
    else if(entry.action==='INCIDENT_CREATED')details.push(`Estado inicial: ${INCIDENT_LABELS[entry.status]}`);
    if(entry.previousAssigneeId!==entry.assigneeId)details.push(`Responsable: ${entry.assigneeName||'Sin asignar'}`);
    if(entry.note)details.push(entry.note);
    detail.textContent=details.join(' · ')||'Sin cambios adicionales.';
    row.append(heading,when,detail);return row;
  }));
}
async function selectIncident(item){
  incidentSelectedId=item.storageId;
  $('#incident-detail').hidden=false;
  text('#incident-title',`Anomalía · Nodo ${item.nodeId}`);
  text('#incident-meta',`Registro ${item.storageId} · ${formatDateTime(item.ingestedAt)} · ${item.origin==='SIMULATED'?'Simulado':'Real'} · ${item.freshness==='CURRENT'?'vigente al recibir':'vigencia desconocida / histórico'} · cobertura no garantizada.`);
  $('#incident-edit-status').value=item.status;
  const assignee=$('#incident-assignee');
  const eligible=incidentUsers.filter(candidate=>candidate.active&&candidate.sectors.includes($('#incident-sector').value));
  const options=[Object.assign(document.createElement('option'),{value:'',textContent:'Sin asignar'}),...eligible.map(candidate=>Object.assign(document.createElement('option'),{value:candidate.id,textContent:`${candidate.username} · ${candidate.role}`}))];
  if(item.assigneeId&&!eligible.some(candidate=>candidate.id===item.assigneeId))
    options.push(Object.assign(document.createElement('option'),{value:item.assigneeId,textContent:`${item.assigneeName||'Responsable actual'} · ya no disponible`}));
  assignee.replaceChildren(...options);assignee.value=item.assigneeId||'';
  $('#incident-note').value='';
  renderIncidentList(incidentItems);
  await loadIncidentActivity(item);
}
async function loadIncidents(){
  const sectorId=$('#incident-sector').value;
  if(!sectorId){empty($('#incident-results'),'Sin sectores autorizados','No hay un sector disponible para consultar.');return;}
  const params=new URLSearchParams({sectorId,origin:$('#incident-origin').value,status:$('#incident-status').value,cursor:incidentCursor,limit:'20'});
  const [data,users]=await Promise.all([request('/api/v1/incidents?'+params),request('/api/v1/users')]);
  incidentUsers=users.users;
  incidentNext=data.nextCursor;
  $('#incident-next').hidden=!incidentNext;
  $('#incident-summary').dataset.total=String(data.total);
  text('#incident-summary',`${data.total} incidente(s) · página de ${data.items.length} · origen ${data.origin}. La cobertura histórica no está garantizada.`);
  incidentItems=data.items;
  renderIncidentList(data.items);
  const selected=data.items.find(item=>item.storageId===incidentSelectedId);
  if(selected)await selectIncident(selected);
  else {incidentSelectedId=null;$('#incident-detail').hidden=true;}
}
bind('#incident-load','click',async()=>{incidentCursor='';incidentSelectedId=null;await loadIncidents()});
for(const id of ['#incident-sector','#incident-origin','#incident-status'])bind(id,'change',async()=>{incidentCursor='';incidentSelectedId=null;await loadIncidents()});
bind('#incident-next','click',async()=>{incidentCursor=incidentNext;await loadIncidents()});
bind('#incident-save','click',async()=>{
  if(!incidentSelectedId)throw new Error('Selecciona un incidente antes de guardar.');
  const note=$('#incident-note').value.trim(),body={status:$('#incident-edit-status').value,assigneeId:$('#incident-assignee').value||null};
  if(note)body.note=note;
  const button=$('#incident-save');button.disabled=true;
  try{
    const result=await request(`/api/v1/incidents/${encodeURIComponent(incidentSelectedId)}`,{method:'PATCH',body});
    $('#incident-note').value='';
    await loadIncidents();
    feedback(result.unchanged?'No había cambios nuevos que guardar.':'Seguimiento del incidente guardado y auditado.',false);
  }finally{button.disabled=false;}
});
function historyQuery(){return new URLSearchParams({sectorId:$('#history-sector').value,origin:$('#history-origin').value,type:$('#history-type').value,from:$('#history-from').value,to:$('#history-to').value,cursor:historyCursor,limit:'20'});}
async function loadHistory(){
  const data=await request('/api/v1/events?'+historyQuery());
  nextCursor=data.nextCursor;
  $('#history-next').hidden=!nextCursor;
  const total=Number(data.total??0);
  text('#history-summary',`${total} evento(s) encontrados · página de ${data.items.length} · retención ${data.retentionDays} días. Las fechas de filtro usan UTC; la tabla muestra hora Bolivia. Es la recepción del servidor, no el instante físico del movimiento.`);
  table($('#history-results'),['ID','EVENTO / NODO','ORIGEN','RECEPCIÓN · HORA BOLIVIA','TIEMPO DE MEDICIÓN'],data.items.map(r=>[
    r.storageId,`${r.event.type} / ${r.event.nodeId}`,r.event.origin,
    new Intl.DateTimeFormat('es-BO',{dateStyle:'short',timeStyle:'medium',timeZone:'America/La_Paz'}).format(new Date(r.ingestedAt)),
    r.event.timeSource
  ]));
}
bind('#history-load','click',async()=>{historyCursor='0';await loadHistory()});bind('#history-next','click',async()=>{historyCursor=nextCursor;await loadHistory()});
for(const id of ['#history-type','#history-from','#history-to','#history-origin','#history-sector'])bind(id,'change',async()=>{historyCursor='0';await loadHistory()});
for(const format of ['csv','json'])bind('#export-'+format,'click',async()=>{const response=await fetch(api.url(`/api/v1/export/events.${format}?${historyQuery()}`),{credentials:'same-origin',cache:'no-store'});if(!response.ok){const r=await response.json();throw new Error(r.error.message)}const url=URL.createObjectURL(await response.blob()),a=document.createElement('a');a.href=url;a.download=`sismoalert-${$('#history-origin').value.toLowerCase()}-events.${format}`;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);});
async function loadUsers(){
  const {users}=await request('/api/v1/users');const list=$('#users-list');list.replaceChildren();
  for(const u of users){const row=document.createElement('div');row.className='account-row';const name=document.createElement('strong');name.textContent=u.username;const state=document.createElement('small');state.textContent=`${u.active?'Activa':'Desactivada'} · ${u.sectors.join(', ')}`;const activity=document.createElement('small');activity.textContent=`Último acceso: ${u.last_login_at?formatDateTime(u.last_login_at):'Nunca'} · Sesiones activas: ${u.active_sessions}`;const controls=document.createElement('div');controls.className='toolbar';const role=document.createElement('select');role.setAttribute('aria-label',`Rol de ${u.username}`);for(const r of ['USUARIO','ADMINISTRADOR']){const o=document.createElement('option');o.value=r;o.textContent=r;role.append(o)}role.value=u.role;
    const scope=document.createElement('select');scope.multiple=true;scope.setAttribute('aria-label',`Sectores de ${u.username}`);for(const s of user.sectors){const o=document.createElement('option');o.value=s;o.textContent=s;o.selected=u.sectors.includes(s);scope.append(o)}
    for(const [label,body] of [['Guardar permisos',()=>({role:role.value,sectors:[...scope.selectedOptions].map(o=>o.value)})],[u.active?'Desactivar':'Activar',()=>({active:!u.active})]]){const button=document.createElement('button');button.className='button secondary';button.textContent=label;button.addEventListener('click',async()=>{try{await request(`/api/v1/users/${u.id}`,{method:'PATCH',body:body()});if(u.id===user?.id){clearPrivate();location.hash='/cuenta';}else await loadUsers();feedback('Cuenta actualizada; sesiones revocadas.',false);}catch(e){feedback(e.message)}});controls.append(button)}
    const revoke=document.createElement('button');revoke.className='button secondary';revoke.textContent='Revocar sesiones';revoke.disabled=u.active_sessions===0;revoke.addEventListener('click',async()=>{
      if(!window.confirm(`¿Revocar todas las sesiones de ${u.username}?${u.id===user?.id?' Esta sesión también terminará.':''}`))return;
      try{
        const result=await request(`/api/v1/users/${u.id}/sessions`,{method:'DELETE'});
        if(result.selfRevoked){clearPrivate();applyAuthGate();location.hash='/cuenta';feedback('Todas las sesiones de la cuenta fueron revocadas.',false);}
        else {await loadUsers();feedback(`${result.revoked} sesión(es) revocadas.`,false);}
      }catch(e){feedback(e.message);}
    });controls.append(revoke);
    row.append(name,state,activity,role,scope,controls);list.append(row);
  }
  return users;
}
bind('#create-user','submit',async e=>{e.preventDefault();const form=new FormData(e.target);await request('/api/v1/users',{method:'POST',body:{username:form.get('username'),password:form.get('password'),role:form.get('role'),sectors:form.getAll('sectors')}});e.target.reset();await loadUsers();feedback('Cuenta creada.',false)});
async function loadAuditActors(){
  const {users}=await request('/api/v1/users'),select=$('#audit-actor'),previous=select.value;
  select.replaceChildren(new Option('Todas',''),...users.map(account=>new Option(account.username,account.id)));
  if(users.some(account=>account.id===previous))select.value=previous;
}
function auditQuery(){
  return new URLSearchParams({sectorId:$('#audit-sector').value,actorId:$('#audit-actor').value,action:$('#audit-action').value.trim().toUpperCase(),
    from:$('#audit-from').value,to:$('#audit-to').value,cursor:auditCursor,limit:'50'});
}
async function loadAudit(){
  const r=await request('/api/v1/audit?'+auditQuery());auditNext=r.nextCursor;$('#audit-next').hidden=!auditNext;
  text('#audit-summary',`${r.total} acción(es) coinciden · página de ${r.items.length}. Fechas en UTC del servidor.`);
  table($('#audit-results'),['ID','CUENTA','ACCIÓN','RECURSO','RESULTADO','FECHA UTC'],r.items.map(i=>[
    i.id,i.actor_name||'Sistema',i.action,i.resource,i.outcome,new Intl.DateTimeFormat('es-BO',{dateStyle:'short',timeStyle:'medium',timeZone:'UTC'}).format(new Date(i.created_at))
  ]));
}
bind('#audit-load','click',async()=>{auditCursor='0';await loadAudit()});
bind('#audit-next','click',async()=>{auditCursor=auditNext;await loadAudit()});
for(const id of ['#audit-sector','#audit-actor','#audit-action','#audit-from','#audit-to'])bind(id,'change',async()=>{auditCursor='0';await loadAudit()});
async function loadConfig(){const r=await request('/api/v1/config?'+new URLSearchParams({sectorId:$('#config-sector').value}));configVersion=r.version;$('#config-form textarea').value=r.desired.notice;text('#config-version',`Versión ${r.version} · no aplicada al hardware`);}
bind('#config-sector','change',loadConfig);bind('#config-form','submit',async e=>{e.preventDefault();await request('/api/v1/config',{method:'PATCH',body:{sectorId:$('#config-sector').value,expectedVersion:configVersion,notice:e.target.elements.notice.value}});await loadConfig();feedback('Aviso publicado para las cuentas autorizadas del sector.',false)});
function fillNodeLocation(){
  const id=$('#node-location-node').value,entry=nodeLocations.get(id),form=$('#node-location-form');
  nodeLocationVersion=entry?.version??0;text('#node-location-version',`Versión ${nodeLocationVersion} · no aplicada al hardware`);
  form.elements.latitude.value=entry?.location?.latitude??'';
  form.elements.longitude.value=entry?.location?.longitude??'';
  form.elements.radiusM.value=entry?.location?.radiusM??'';
  form.elements.physicalInstallationVerified.checked=entry?.location?.physicalInstallationVerified===true;
}
async function loadNodeLocations(){
  const sectorId=$('#node-location-sector').value;
  if(!sectorId){$('#node-location-node').replaceChildren();nodeLocations.clear();fillNodeLocation();return;}
  const {nodes}=await request('/api/v1/node-locations?'+new URLSearchParams({sectorId}));
  const select=$('#node-location-node'),previous=select.value;
  nodeLocations=new Map(nodes.map(node=>[`${node.gatewayId}/${node.id}`,node]));
  select.replaceChildren(...nodes.map(node=>{const option=document.createElement('option');option.value=`${node.gatewayId}/${node.id}`;option.textContent=`${node.gatewayId} · nodo ${node.id} · ${node.version?'ubicación v'+node.version:'sin ubicación administrativa'}`;return option}));
  if(nodeLocations.has(previous))select.value=previous;
  fillNodeLocation();
  if(!nodes.length)text('#node-location-version','No hay nodos REAL aprovisionados en este sector.');
}
bind('#node-location-sector','change',loadNodeLocations);bind('#node-location-node','change',fillNodeLocation);
bind('#node-location-form','submit',async e=>{
  e.preventDefault();const form=e.target,entry=nodeLocations.get($('#node-location-node').value);
  if(!entry)throw new Error('No hay un nodo REAL para configurar.');
  const radius=form.elements.radiusM.value;
  const result=await request('/api/v1/node-locations',{method:'PATCH',body:{
    sectorId:$('#node-location-sector').value,gatewayId:entry.gatewayId,nodeId:entry.id,expectedVersion:nodeLocationVersion,
    latitude:Number(form.elements.latitude.value),longitude:Number(form.elements.longitude.value),
    radiusM:radius===''?null:Number(radius),physicalInstallationVerified:form.elements.physicalInstallationVerified.checked,
  }});
  await loadNodeLocations();feedback(`Ubicación guardada en versión ${result.version}; no aplicada al hardware.`,false);
});
window.addEventListener('hashchange',route);window.addEventListener('resize',()=>{render();map.draw()});
document.addEventListener('visibilitychange',()=>{if(!document.hidden){receiver=false;timeline.gap(performance.now());render();}});
async function boot(){try{const r=await api.request('/api/v1/me');user=r.user;api.csrf=r.csrfToken;}catch{}const authed=applyAuthGate();updateAccount();renderEvents();await route();if(authed)poller.start();setInterval(render,500);}
boot();
