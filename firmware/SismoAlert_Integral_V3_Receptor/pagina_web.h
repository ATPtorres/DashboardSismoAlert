#pragma once
// Pagina separada del .ino para evitar inserciones del preprocesador Arduino.
const char PAGINA[] PROGMEM = R"HTML(<!doctype html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SismoAlert Offline · mapa compatible</title><style>
:root{font-family:system-ui,sans-serif;color:#172b42;background:#eef3f8}*{box-sizing:border-box}
body{margin:0}main{max-width:940px;margin:auto;padding:24px 16px}header{display:flex;justify-content:space-between;gap:12px;align-items:center}
h1{margin:0;font-size:26px}h2{font-size:18px;margin:0 0 10px}.tag{border:1px solid #b9c9d9;border-radius:30px;padding:6px 12px;font-size:13px}
p{line-height:1.5}.estado{padding:24px;border-radius:18px;margin:22px 0;background:#fff;border-left:8px solid #748296}
.normal{border-color:#168252}.alerta{border-color:#ca3434;background:#fff1f1}.referencia{border-color:#c58b16}.sin{border-color:#748296}
#estado{font-size:28px;font-weight:750}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px}
.card{background:white;border-radius:14px;padding:18px}.numero{font-size:28px;font-weight:700}.muted{color:#53677b;font-size:14px}
.ejes{display:flex;justify-content:space-between;gap:10px;font-variant-numeric:tabular-nums}.ejes span{display:block}footer{margin-top:22px;color:#53677b;font-size:13px;line-height:1.5}
dialog{max-width:430px;border:2px solid #ca3434;border-radius:18px;padding:24px}dialog::backdrop{background:#12223399}button{background:#173c61;color:white;padding:12px 18px;border:0;border-radius:8px;font:inherit;cursor:pointer}
.mapaCard{margin-top:18px;padding:16px;background:white;border-radius:16px}.mapaTools{display:flex;flex-wrap:wrap;gap:8px;margin:10px 0}.mapaTools button{padding:8px 14px}.mapaWrap{position:relative;border:1px solid #c6d2dd;border-radius:12px;overflow:hidden;background:#eef0e9}#mapa{display:block;width:100%;height:380px;touch-action:none;cursor:grab}#mapa:active{cursor:grabbing}.mapaAtrib{font-size:11px;line-height:1.5;margin:8px 0;color:#53677b}.mapaAtrib a{color:#244d75}@media(max-width:480px){#mapa{height:340px}}
</style></head><body><main>
<header><h1>SismoAlert</h1><span class="tag">Red local · sin internet</span></header>
<p class="muted">Monitoreo experimental de movimiento · Nodo 1 · Panel Integral V3</p>
<section id="tarjetaEstado" class="estado sin" aria-live="polite"><div id="estado">Conectando al receptor…</div><p id="detalle">Esperando el estado del sistema.</p></section>
<p class="muted">Enlace ESP-NOW configurado con cifrado CCMP. Validación mediante pruebas de la pareja.</p>
<p class="muted" id="diagnosticoPanel" aria-live="polite">Iniciando consulta de lecturas…</p>
<div class="grid">
<section class="card"><h2>Ubicación configurada</h2><div>Latitud: <strong id="latitud">—</strong></div><div>Longitud: <strong id="longitud">—</strong></div><p class="muted" id="geoEdad">Sin ubicación recibida.</p></section>
<section class="card"><h2>Área de referencia</h2><div class="numero" id="radio">—</div><p class="muted">Radio visual de demostración; no indica cobertura, epicentro ni zona de daño.</p></section>
<section class="card"><h2>Cambio respecto al reposo</h2><div class="numero" id="cambio">—</div><p class="muted">Desviación de aceleración en g.</p></section>
<section class="card"><h2>Señal recibida</h2><div class="numero" id="rssi">—</div><p class="muted">Intensidad de señal del emisor.</p></section>
<section class="card"><h2>Última muestra</h2><div class="numero" id="secuencia">—</div><p class="muted" id="edad">Sin datos.</p></section>
<section class="card"><h2>Referencia de reposo</h2><div class="numero" id="referencia">—</div><p class="muted">Mantén el sensor inmóvil durante la toma.</p></section>
<section class="card"><h2>Aceleración · g</h2><div class="ejes"><div>X<span id="ax">—</span></div><div>Y<span id="ay">—</span></div><div>Z<span id="az">—</span></div></div><p class="muted">Incluye gravedad. Lecturas sin calibración completa.</p></section>
<section class="card"><h2>Giro · grados/s</h2><div class="ejes"><div>X<span id="gx">—</span></div><div>Y<span id="gy">—</span></div><div>Z<span id="gz">—</span></div></div><p class="muted">Lecturas originales del giroscopio.</p></section>
</div>

<section class="mapaCard"><h2>Ubicación del nodo · mapa offline</h2>
<p class="muted" id="mapaEstado">Cargando cartografía del receptor…</p>
<div class="mapaTools"><button id="mapaMas" aria-label="Acercar mapa">+</button><button id="mapaMenos" aria-label="Alejar mapa">−</button><button id="mapaCentrar">Centrar nodo</button></div>
<div class="mapaWrap"><canvas id="mapa" aria-label="Mapa local del nodo. Usa los botones para ampliar o centrar y arrastra para desplazarte."></canvas></div>
<p class="mapaAtrib">© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap contributors</a> · ODbL 1.0. <a href="/mapa-local.json" download="mapa_local.json">Datos cartográficos locales</a>. Extracto precargado alrededor de la ubicación de demostración.</p>
<p class="muted">El círculo rojo indica un radio de referencia visual de 100 m durante la alerta. No representa epicentro, daño ni alcance del sensor. Arrastra el mapa para desplazarte.</p>
</section>

<footer>Este prototipo detecta cambios locales de movimiento. No confirma terremotos ni sustituye alertas oficiales. La alarma de la placa funciona de forma independiente del navegador.</footer>
<dialog id="aviso"><h2>Vibración anómala detectada</h2><p>Se registró movimiento en el Nodo 1. Evento pendiente de verificación.</p><p id="ubicacionAviso"></p><button id="cerrar">Cerrar aviso</button></dialog>
<section class="mapaCard"><h2>Vibración en tiempo real</h2>
<p class="muted">Cambio de aceleración respecto al reposo, en g. Umbrales provisionales: entrada 0,12 g; salida 0,06 g. Se muestran hasta 240 muestras recibidas por este navegador.</p>
<canvas id="graficaV3" style="width:100%;height:230px" aria-label="Gráfica de vibración y umbrales"></canvas>
<p class="muted" id="graficaTexto">Esperando muestras. La gráfica se pausa si falla el sensor o el enlace.</p>
</section>
<section class="mapaCard"><h2>Estado del nodo y confirmaciones</h2>
<p id="diagnosticoV3">Esperando al emisor…</p><p class="muted" id="ackV3">Sin eventos confirmados.</p>
</section>
<section class="mapaCard"><h2>Prueba de entrega y señal</h2>
<p>Inicia una serie de 300 mensajes desde aquí, sin reiniciar las placas. Mantén el panel visible y el mapa cargado; anota distancia y obstáculos al guardar el resultado.</p>
<button id="iniciarQosV3">Iniciar prueba de 300 mensajes</button>
<a href="/qos.csv" download="SismoAlert_QoS_V3.csv">Descargar resultado CSV</a>
<p id="qosV3" aria-live="polite">Consultando pruebas…</p>
<p class="muted">Esta versión transmite 104 bytes cada 250 ms nominales. Los eventos y confirmaciones generan tráfico adicional. Los ensayos anteriores de 56 bytes corresponden a otra versión.</p>
</section>
<section class="mapaCard"><h2>Historial de eventos</h2>
<a href="/historial.csv" download="SismoAlert_Historial_V3.csv">Descargar historial CSV</a>
<button id="historialV3" style="margin-left:10px">Actualizar lista</button>
<p class="muted" id="persistenciaV3">Últimos 64 eventos. Tiempo desde cada arranque, sin hora de internet. Copia en memoria cada 30 segundos; un corte puede perder los eventos aún no guardados.</p>
<div style="max-height:260px;overflow:auto"><table style="width:100%;text-align:left"><thead><tr><th>Tiempo desde arranque</th><th>Evento</th><th>Detalle</th></tr></thead><tbody id="filasV3"></tbody></table></div>
</section>

</main><script>

(function(){
 function $(id){return document.getElementById(id);}
 var anterior='',esperando=false,reintento=null;
 var etiquetas={NORMAL:'En reposo',ALERTA:'Movimiento detectado',REFERENCIA:'Tomando referencia',ERROR_SENSOR:'Falla del sensor',SIN_ENLACE:'Sin datos del emisor',INICIANDO:'Iniciando receptor'};
 function numero(valor,decimales){var n=Number(valor);return isFinite(n)?n.toFixed(decimales):'—';}
 function mapa(d){if(window.SismoMapa){try{window.SismoMapa.actualizar(d);}catch(error){console.warn(error);}}}
 function dialogoAbrir(){var el=$('aviso');if(el.open)return;try{if(typeof el.showModal==='function')el.showModal();else el.setAttribute('open','');}catch(error){el.setAttribute('open','');}}
 $('cerrar').onclick=function(){var el=$('aviso');if(typeof el.close==='function')el.close();else el.removeAttribute('open');};
 function pintar(d){
  if(!d||typeof d.estado!=='string')throw Error('La respuesta no contiene un estado valido');
  $('latitud').textContent=d.hayDatos?numero(d.latitud,5):'—';
  $('longitud').textContent=d.hayDatos?numero(d.longitud,5):'—';
  $('radio').textContent=d.hayDatos?d.radioReferenciaM+' m':'—';
  $('geoEdad').textContent=d.hayDatos?'Nodo '+d.nodo+' · ubicación fija de demostración'+(d.enlace?'':' · último registro, sin enlace'):'Sin ubicación recibida.';
  $('ubicacionAviso').textContent=d.hayDatos?'Ubicación configurada: '+numero(d.latitud,5)+', '+numero(d.longitud,5):'';
  var s=d.estado;
  $('estado').textContent=etiquetas[s]||s;
  $('tarjetaEstado').className='estado '+(s==='NORMAL'?'normal':s==='ALERTA'?'alerta':s==='REFERENCIA'?'referencia':'sin');
  $('detalle').textContent=s==='ERROR_SENSOR'?'El emisor responde, pero no puede leer el MPU6050. No hay detección disponible.':s==='ALERTA'?'El receptor activa el indicador rojo y el buzzer.':s==='NORMAL'?'El sensor está dentro de la referencia de reposo.':s==='REFERENCIA'?'Deja el sensor inmóvil para establecer una referencia estable.':'Comprueba que el emisor tenga alimentación y esté dentro de alcance.';
  $('secuencia').textContent=d.hayDatos?'#'+d.secuencia:'—';
  $('edad').textContent=d.hayDatos?'Antigüedad: '+numero(Number(d.antiguedadMs)/1000,1)+' s':'Todavía no se recibieron muestras.';
  $('referencia').textContent=!d.enlace?'Sin enlace':!d.sensorOK?'Sensor con falla':d.referenciaLista?'Lista':d.muestrasReferencia+'/40';
  $('rssi').textContent=d.enlace?d.rssi+' dBm':'—';
  $('cambio').textContent=d.enlace&&d.referenciaLista?numero(d.cambio,3)+' g':'—';
  var ejes=['ax','ay','az','gx','gy','gz'];
  for(var i=0;i<ejes.length;i++){var k=ejes[i];$(k).textContent=d.enlace&&d.sensorOK?numero(d[k],k.charAt(0)==='a'?3:2):'—';}
  if(s==='ALERTA'&&anterior!=='ALERTA')dialogoAbrir();
  anterior=s;window.ultimoEstadoSismo=d;
  $('diagnosticoPanel').textContent='Lecturas actualizadas · muestra #'+d.secuencia+' · HTTP 200';
  mapa(d);
  window.dispatchEvent(new CustomEvent('sismoestado',{detail:d}));
 }
 function errorPanel(mensaje){
  $('estado').textContent='Lecturas sin actualizar';$('tarjetaEstado').className='estado sin';
  $('detalle').textContent='La alarma física sigue funcionando. Comprueba la conexión al Wi-Fi de SismoAlert.';
  $('diagnosticoPanel').textContent=mensaje;
  $('edad').textContent='Estado actual no disponible.';
  var ids=['ax','ay','az','gx','gy','gz','rssi','cambio'];for(var i=0;i<ids.length;i++)$(ids[i]).textContent='—';
  anterior='';
  window.dispatchEvent(new CustomEvent('sismoestado',{detail:{enlace:false,sensorOK:false,arranque:window.ultimoEstadoSismo?window.ultimoEstadoSismo.arranque:0,evento:0,confirmado:0}}));
  if(window.ultimoEstadoSismo){var previo={};for(var k in window.ultimoEstadoSismo)previo[k]=window.ultimoEstadoSismo[k];previo.enlace=false;previo.estado='SIN_RECEPTOR';mapa(previo);}
 }
 window.addEventListener('error',function(evento){$('diagnosticoPanel').textContent='Error de página: '+String(evento.message||'sin detalle').slice(0,160);});
 function programar(){esperando=false;clearTimeout(reintento);reintento=setTimeout(actualizar,700);}
 function actualizar(){
  if(esperando)return;esperando=true;
  $('diagnosticoPanel').textContent='Consultando lecturas del receptor…';
  try{
   var xhr=new XMLHttpRequest();xhr.open('GET','/api/estado?t='+new Date().getTime(),true);xhr.timeout=5000;
   xhr.onload=function(){try{if(xhr.status!==200)throw Error('Respuesta HTTP '+xhr.status);var d;try{d=JSON.parse(xhr.responseText);}catch(error){throw Error('JSON no válido. Inicio de respuesta: '+xhr.responseText.slice(0,90));}pintar(d);}catch(error){errorPanel(error.message||String(error));}finally{programar();}};
   xhr.onerror=function(){errorPanel('No se pudo consultar /api/estado. Revisa Wi-Fi y datos móviles.');programar();};
   xhr.ontimeout=function(){errorPanel('La consulta de /api/estado superó 5 segundos. Se reintentará.');programar();};
   xhr.onabort=function(){errorPanel('Consulta interrumpida. Se reintentará.');programar();};
   xhr.send();
  }catch(error){errorPanel('No se pudo iniciar la consulta: '+(error.message||String(error)));programar();}
 }
 actualizar();
})();

</script>
<script>
(function(){
function $(id){return document.getElementById(id);}
try{
let cartografia=null, estadoMapa=null, primerCentro=false, anteriorAlertaMapa=false;
let centroMapa=[0,0], metrosPixel=1.5;
const lienzo=$('mapa');
if(!lienzo||typeof lienzo.getContext!=='function')throw Error('Canvas no disponible');
const ctx=lienzo.getContext('2d');
if(!ctx)throw Error('No se pudo iniciar el mapa en este navegador');
let anchoMapa=0,altoMapa=0;
function proyectar(lat,lon){const o=cartografia.origin,k=Math.PI/180,R=6371000;return [R*Math.cos(o[0]*k)*(lon-o[1])*k,-R*(lat-o[0])*k];}
function pantalla(p){return [(p[0]-centroMapa[0])/metrosPixel+anchoMapa/2,(p[1]-centroMapa[1])/metrosPixel+altoMapa/2];}
function ruta(p){ctx.beginPath();p.forEach((v,i)=>{const a=pantalla(v);i?ctx.lineTo(a[0],a[1]):ctx.moveTo(a[0],a[1]);});}
function dibujarMapa(){
 if(!anchoMapa||!altoMapa)return;
 ctx.clearRect(0,0,anchoMapa,altoMapa);ctx.fillStyle='#eef0e9';ctx.fillRect(0,0,anchoMapa,altoMapa);
 if(!cartografia){ctx.fillStyle='#53677b';ctx.font='14px system-ui';ctx.fillText('Esperando cartografía local…',18,30);return;}
 const b=cartografia.bounds,a=pantalla([b[0],b[1]]),z=pantalla([b[2],b[3]]);
 ctx.fillStyle='#e0e4e7';ctx.fillRect(0,0,anchoMapa,altoMapa);ctx.fillStyle='#f5f3ec';ctx.fillRect(a[0],a[1],z[0]-a[0],z[1]-a[1]);
 ctx.save();ctx.beginPath();ctx.rect(a[0],a[1],z[0]-a[0],z[1]-a[1]);ctx.clip();
 for(const f of cartografia.features){if(f.k==='road')continue;ruta(f.p);ctx.closePath();ctx.fillStyle=f.k==='park'?'#cde2bd':f.k==='water'?'#a7d1e4':'#ddd8cc';ctx.fill();if(f.k==='building'){ctx.strokeStyle='#c8c1b3';ctx.lineWidth=.5;ctx.stroke();}}
 const roads=cartografia.features.filter(f=>f.k==='road');
 const principal=t=>['trunk','primary','secondary','tertiary','primary_link','secondary_link'].includes(t);
 for(const borde of [true,false])for(const f of roads){ruta(f.p);const grande=principal(f.t),peaton=['footway','path','steps','pedestrian','cycleway'].includes(f.t);ctx.lineWidth=(grande?8:peaton?2:4)+(borde?2:0);ctx.strokeStyle=borde?'#c9c5bb':grande?'#f5d69a':peaton?'#dfd5c6':'#fff';ctx.lineJoin='round';ctx.lineCap='round';ctx.stroke();}
 const cajas=[],nombres=new Set();ctx.font='11px system-ui';ctx.textAlign='center';ctx.textBaseline='middle';
 for(const f of roads){if(!f.n||nombres.has(f.n)||nombres.size>=16)continue;let mejor=null,largo=0;for(let i=1;i<f.p.length;i++){const p=pantalla(f.p[i-1]),q=pantalla(f.p[i]),l=Math.hypot(q[0]-p[0],q[1]-p[1]);if(l>largo){largo=l;mejor=[(p[0]+q[0])/2,(p[1]+q[1])/2];}}
  const w=ctx.measureText(f.n).width+8;if(!mejor||largo<Math.min(w,80)||mejor[0]<w/2||mejor[0]>anchoMapa-w/2||mejor[1]<22||mejor[1]>altoMapa-35)continue;
  const caja=[mejor[0]-w/2,mejor[1]-8,w,16];if(cajas.some(c=>caja[0]<c[0]+c[2]&&caja[0]+w>c[0]&&caja[1]<c[1]+c[3]&&caja[1]+16>c[1]))continue;
  cajas.push(caja);nombres.add(f.n);ctx.strokeStyle='#fff';ctx.lineWidth=3;ctx.strokeText(f.n,...mejor);ctx.fillStyle='#5c615f';ctx.fillText(f.n,...mejor);
 }
 ctx.restore();
 if(estadoMapa&&estadoMapa.hayDatos){const p=pantalla(proyectar(estadoMapa.latitud,estadoMapa.longitud));const alerta=estadoMapa.enlace&&estadoMapa.estado==='ALERTA';
  if(alerta){ctx.beginPath();ctx.arc(p[0],p[1],estadoMapa.radioReferenciaM/metrosPixel,0,Math.PI*2);ctx.fillStyle='#dc303032';ctx.fill();ctx.strokeStyle='#cf3030';ctx.lineWidth=2;ctx.stroke();}
  ctx.beginPath();ctx.arc(p[0],p[1],8,0,Math.PI*2);ctx.fillStyle=!estadoMapa.enlace?'#748296':alerta?'#cf3030':estadoMapa.estado==='ERROR_SENSOR'?'#b57916':'#157d57';ctx.fill();ctx.strokeStyle='#fff';ctx.lineWidth=3;ctx.stroke();
  ctx.font='bold 12px system-ui';ctx.textAlign='center';ctx.fillStyle='#172b42';ctx.strokeStyle='#fff';ctx.lineWidth=4;ctx.strokeText('Nodo '+estadoMapa.nodo,p[0],p[1]-19);ctx.fillText('Nodo '+estadoMapa.nodo,p[0],p[1]-19);
 }
 ctx.font='bold 13px system-ui';ctx.textAlign='left';ctx.textBaseline='alphabetic';ctx.fillStyle='#344a5d';ctx.fillText('N ↑',14,24);
 const deseado=anchoMapa*.22*metrosPixel;const base=10**Math.floor(Math.log10(deseado));const opciones=[1,2,5,10].map(v=>v*base).filter(v=>v<=deseado);const distancia=opciones.length?opciones[opciones.length-1]:base;
 const px=distancia/metrosPixel;ctx.fillStyle='#ffffffdd';ctx.fillRect(8,altoMapa-38,px+20,32);ctx.strokeStyle='#344a5d';ctx.lineWidth=2;ctx.beginPath();ctx.moveTo(16,altoMapa-18);ctx.lineTo(16+px,altoMapa-18);ctx.stroke();ctx.font='11px system-ui';ctx.fillStyle='#344a5d';ctx.fillText(distancia+' m',16,altoMapa-24);
}
function ajustarLienzo(){const r=lienzo.getBoundingClientRect(),dpr=window.devicePixelRatio||1;anchoMapa=r.width;altoMapa=r.height;lienzo.width=Math.round(r.width*dpr);lienzo.height=Math.round(r.height*dpr);ctx.setTransform(dpr,0,0,dpr,0,0);dibujarMapa();}
function centrarNodo(){if(cartografia&&estadoMapa&&estadoMapa.hayDatos)centroMapa=proyectar(estadoMapa.latitud,estadoMapa.longitud);else centroMapa=[0,0];dibujarMapa();}
function ampliar(factor){metrosPixel=Math.max(.25,Math.min(5,metrosPixel*factor));dibujarMapa();}
$('mapaMas').onclick=()=>ampliar(.7);$('mapaMenos').onclick=()=>ampliar(1/.7);$('mapaCentrar').onclick=centrarNodo;
lienzo.addEventListener('wheel',e=>{e.preventDefault();ampliar(e.deltaY<0?.8:1.25);},{passive:false});
let arrastre=null;lienzo.addEventListener('pointerdown',e=>{arrastre={x:e.clientX,y:e.clientY,c:[...centroMapa]};lienzo.setPointerCapture(e.pointerId);});
lienzo.addEventListener('pointermove',e=>{if(arrastre){centroMapa=[arrastre.c[0]-(e.clientX-arrastre.x)*metrosPixel,arrastre.c[1]-(e.clientY-arrastre.y)*metrosPixel];dibujarMapa();}});
for(const evento of ['pointerup','pointercancel','lostpointercapture'])lienzo.addEventListener(evento,()=>arrastre=null);
if(typeof ResizeObserver==='function')new ResizeObserver(ajustarLienzo).observe(lienzo);
else window.addEventListener('resize',ajustarLienzo);
setTimeout(ajustarLienzo,0);
function actualizarMapa(d){estadoMapa=d;if(!cartografia)return;const alerta=d.enlace&&d.estado==='ALERTA';
 if(d.hayDatos&&(!primerCentro||(alerta&&!anteriorAlertaMapa))){primerCentro=true;centrarNodo();}
 anteriorAlertaMapa=alerta;
 let fuera=false;if(d.hayDatos){const p=proyectar(d.latitud,d.longitud),b=cartografia.bounds;fuera=p[0]<b[0]||p[0]>b[2]||p[1]<b[1]||p[1]>b[3];}
 $('mapaEstado').textContent=fuera?'El nodo está fuera del área cartográfica precargada.':!d.hayDatos?'Esperando ubicación del emisor.':!d.enlace?'Última ubicación conocida · sin enlace con el emisor.':d.estado==='ERROR_SENSOR'?'Ubicación configurada · sensor con falla.':alerta?'Alerta de movimiento · círculo rojo de referencia, '+d.radioReferenciaM+' m.':'Ubicación fija de demostración · calles precargadas.';
 dibujarMapa();
}
async function cargarMapa(){try{const r=await fetch('/mapa-local.json');if(!r.ok)throw Error('HTTP');cartografia=await r.json();if(!Array.isArray(cartografia.features)||cartografia.features.length===0)throw Error('Datos');$('mapaEstado').textContent='Cartografía local cargada. Esperando ubicación.';if(estadoMapa)actualizarMapa(estadoMapa);ajustarLienzo();}catch(e){$('mapaEstado').textContent='No se pudo cargar el mapa local. Recarga la página; los estados y la alarma siguen disponibles.';}}


window.SismoMapa={actualizar:function(d){try{actualizarMapa(d);}catch(error){$('mapaEstado').textContent='El mapa no pudo dibujarse. Los datos y la alarma siguen disponibles.';console.warn(error);}}};
if(window.ultimoEstadoSismo)estadoMapa=window.ultimoEstadoSismo;
setTimeout(cargarMapa,800);

}catch(error){var mensaje=document.getElementById('mapaEstado');if(mensaje)mensaje.textContent='Mapa no disponible en este navegador. Los datos y la alarma siguen disponibles.';console.warn(error);}
})();
</script><script>
(function(){
'use strict';
function $(id){return document.getElementById(id);}
function peticion(url,method,cb){var x=new XMLHttpRequest();x.open(method||'GET',url,true);x.timeout=6000;x.onload=function(){var d;try{d=JSON.parse(x.responseText);}catch(e){cb(Error('Respuesta no válida'));return;}if(x.status<200||x.status>=300){cb(Error(d.error||'HTTP '+x.status));return;}cb(null,d);};x.onerror=function(){cb(Error('No se pudo conectar al receptor'));};x.ontimeout=function(){cb(Error('Tiempo de espera agotado'));};x.send();}
var muestras=[],boot=0,ultimo=0,estado=null;
var canvas=$('graficaV3'),ctx=null;try{ctx=canvas.getContext('2d');}catch(e){}
function dibujar(){
 if(!ctx)return;
 var r=canvas.getBoundingClientRect(),w=r.width,h=230,dpr=window.devicePixelRatio||1;
 if(!w)return;canvas.width=Math.round(w*dpr);canvas.height=Math.round(h*dpr);ctx.setTransform(dpr,0,0,dpr,0,0);
 ctx.clearRect(0,0,w,h);ctx.fillStyle='#53677b';ctx.font='12px system-ui';
 var max=.16;for(var i=0;i<muestras.length;i++)max=Math.max(max,muestras[i][2]*1.15);
 var l=48,t=15,b=h-28,dw=w-l-12,dh=b-t;
 function y(g){return b-g/max*dh;}
 function linea(g,color,label){ctx.strokeStyle=color;ctx.setLineDash([5,4]);ctx.beginPath();ctx.moveTo(l,y(g));ctx.lineTo(w-8,y(g));ctx.stroke();ctx.fillStyle=color;ctx.fillText(label,l+4,y(g)-5);}
 linea(.12,'#bf3030','Entrada 0,12 g');linea(.06,'#ab7800','Salida 0,06 g');ctx.setLineDash([]);
 ctx.fillStyle='#53677b';ctx.fillText(max.toFixed(3)+' g',0,t+6);ctx.fillText('0 g',12,b);ctx.fillText('Tiempo del emisor · s',l,b+22);
 var ini=muestras.length?muestras[0][1]:0,fin=muestras.length?muestras[muestras.length-1][1]:ini+1;
 ctx.strokeStyle='#176eab';ctx.lineWidth=2;ctx.beginPath();
 for(var j=0;j<muestras.length;j++){var p=muestras[j],x=l+(p[1]-ini)/Math.max(1,fin-ini)*dw;var discontinuo=j&&p[0]!==muestras[j-1][0]+1;if(!j||discontinuo)ctx.moveTo(x,y(p[2]));else ctx.lineTo(x,y(p[2]));}ctx.stroke();
 if(muestras.length){ctx.fillStyle='#53677b';ctx.fillText((ini/1000).toFixed(1),l,b+12);ctx.fillText((fin/1000).toFixed(1),Math.max(l,w-48),b+12);}
}
window.addEventListener('sismoestado',function(e){
 var d=e.detail;estado=d;
 if(boot!==d.arranque){boot=d.arranque;ultimo=0;muestras=[];}
 if(d.enlace&&d.sensorOK&&d.referenciaLista){
  var pp=d.puntos||[];for(var i=0;i<pp.length;i++)if(pp[i][0]>ultimo){muestras.push(pp[i]);ultimo=pp[i][0];}
  if(muestras.length>240)muestras.splice(0,muestras.length-240);
 }
 dibujar();
 $('graficaTexto').textContent=!d.enlace?'Sin enlace: gráfica pausada.':!d.sensorOK?'Falla del sensor: gráfica pausada.':!d.referenciaLista?'Estableciendo referencia de reposo…':muestras.length+' muestras · último cambio '+Number(d.cambio).toFixed(4)+' g. Las pérdidas se muestran como cortes.';
 $('diagnosticoV3').textContent=!d.enlace?'Sin comunicación con el emisor.':!d.sensorOK?'Emisor conectado · MPU6050 con falla. Revisa el cableado con el equipo apagado.':d.referenciaLista?'Emisor y sensor operativos.':'Emisor conectado · tomando referencia del sensor.';
 $('ackV3').textContent='Último evento generado: '+d.evento+' · último ACK recibido por emisor: '+d.confirmado+(d.sinAck?' · hay eventos que agotaron sus reintentos.':'')+' El ACK confirma recepción por el programa; no la lectura del aviso por una persona.';
 if(d.historialPersistente===false)$('persistenciaV3').textContent='Memoria persistente no disponible: historial solo en RAM; descarga antes de apagar.';
});
window.addEventListener('resize',dibujar);
var etiquetas={SIN_PRUEBA:'Sin prueba',ESPERANDO_EMISOR:'Esperando confirmación del emisor',EN_CURSO:'Midiendo',CERRANDO:'Cerrando ventana',FINALIZADA:'Finalizada',INCOMPLETA:'Incompleta: repetir'};
var consultaQos=false;
function mostrarQos(d){
 var activa=['ESPERANDO_EMISOR','EN_CURSO','CERRANDO'].indexOf(d.fase)>=0;
 $('iniciarQosV3').disabled=activa;
 var s=(etiquetas[d.fase]||d.fase)+' · sesión '+d.sesion+' · únicos '+d.unicos+'/300 · duplicados '+d.duplicados;
 if(d.fase==='FINALIZADA')s+=' · intentos '+d.intentos+' · entrega '+d.pdr+' % · RSSI '+d.rssiMedio+' dBm · descartes '+d.descartes;
 if(d.restaurada)s+=' · resultado recuperado de memoria, de una prueba anterior';
 if(d.invalida)s+=' · ENSAYO INVÁLIDO: hubo reinicio o falla del sensor';
 $('qosV3').textContent=s;
}
function consultar(){if(consultaQos)return;consultaQos=true;peticion('/api/qos?t='+Date.now(),'GET',function(err,d){consultaQos=false;if(err)$('qosV3').textContent=err.message;else mostrarQos(d);});}
function historial(){peticion('/api/historial?t='+Date.now(),'GET',function(err,d){if(err){$('filasV3').textContent=err.message;return;}var nombres={INICIO_RECEPTOR:'Receptor encendido',CAMBIO_ESTADO:'Cambio de estado',ARRANQUE_EMISOR:'Emisor encendido',EVENTO_RECIBIDO:'Evento recibido',QOS_INICIO:'Prueba iniciada',QOS_FIN:'Prueba terminada',QOS_INCOMPLETA:'Prueba interrumpida',ERROR_LOCAL_ACK:'Error de confirmación'};var estados={0:'Tomando referencia',1:'Reposo',2:'Movimiento',3:'Sensor con falla',9:'Sin enlace'};var cuerpo=$('filasV3');cuerpo.textContent='';d.slice().reverse().forEach(function(r){var tr=document.createElement('tr');var detalle=r.evento==='CAMBIO_ESTADO'?estados[r.detalle]:r.evento==='INICIO_RECEPTOR'?'Versión '+r.detalle:'Registro '+r.detalle;[(r.ms/1000).toFixed(1)+' s',nombres[r.evento]||r.evento,detalle].forEach(function(v){var td=document.createElement('td');td.textContent=String(v);tr.appendChild(td);});tr.title='Arranque del receptor: '+r.boot;cuerpo.appendChild(tr);});});}
$('iniciarQosV3').onclick=function(){this.disabled=true;peticion('/api/qos/iniciar','POST',function(err,d){if(err){$('qosV3').textContent=err.message;$('iniciarQosV3').disabled=false;}else mostrarQos(d);});};
$('historialV3').onclick=historial;consultar();historial();setInterval(consultar,1500);setInterval(historial,10000);
})();

</script></body></html>)HTML";
