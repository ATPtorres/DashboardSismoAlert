import {sizeCanvas} from './chart.js';
import {validLocation, locationRadius} from '../domain/state.js';

// Mapa local del nodo. Usa el mismo extracto de OpenStreetMap que el firmware
// del receptor (calles, edificios, parques y agua) proyectado en metros sobre
// un canvas. No descarga teselas ni solicita mapas externos: todo el trazado
// viaja con el dashboard en assets/map/local-map.json.
const FEATURE_KINDS = ['road', 'park', 'water', 'building'];
const MAJOR_ROADS = ['trunk', 'primary', 'secondary', 'tertiary', 'primary_link', 'secondary_link'];
const FOOT_ROADS = ['footway', 'path', 'steps', 'pedestrian', 'cycleway'];

export class LocalMap {
  constructor(canvas, message, attribution) {
    Object.assign(this, {canvas, message, attribution, location:null, data:null, alert:false, center:[0, 0], metersPixel:1});
    this.openLink=document.querySelector('#map-open-link');
    this.danger=document.createElement('div');
    this.danger.className='map-danger-zone';this.danger.hidden=true;this.danger.setAttribute('aria-hidden','true');
    canvas.parentElement.append(this.danger);
    canvas.addEventListener('pointerdown', e => { this.drag=[e.clientX,e.clientY,this.center[0],this.center[1]]; canvas.setPointerCapture(e.pointerId); canvas.classList.add('dragging'); });
    canvas.addEventListener('pointermove', e => {
      if(!this.drag)return;
      this.center=[this.drag[2]-(e.clientX-this.drag[0])*this.metersPixel, this.drag[3]-(e.clientY-this.drag[1])*this.metersPixel];
      this.draw();
    });
    canvas.addEventListener('pointerup', () => { this.drag=null; canvas.classList.remove('dragging'); });
    canvas.addEventListener('pointercancel', () => { this.drag=null; canvas.classList.remove('dragging'); });
    canvas.addEventListener('wheel', e => { e.preventDefault(); this.zoomBy(e.deltaY<0?.8:1.25); }, {passive:false});
  }
  async load() {
    try {
      const r = await fetch('assets/map/local-map.json'); if (!r.ok) throw new Error();
      const data = await r.json();
      const originOk = Array.isArray(data.origin) && data.origin.length===2 && data.origin.every(Number.isFinite);
      const boundsOk = Array.isArray(data.bounds) && data.bounds.length===4 && data.bounds.every(Number.isFinite);
      if (!originOk || !boundsOk || !Array.isArray(data.features) || !data.features.length || data.features.length>10000) throw new Error();
      const features = data.features.filter(f => f && FEATURE_KINDS.includes(f.k) && Array.isArray(f.p) && f.p.length>1 && f.p.length<=5000);
      if (!features.length) throw new Error();
      this.data = {origin:data.origin, bounds:data.bounds, features};
      this.attribution.textContent = '© OpenStreetMap contributors · ODbL 1.0';
      this.resetCenter();
    } catch { this.data=null; }
    this.draw();
  }
  // Proyección local aproximada: metros al este y al sur respecto al origen.
  project(latitude, longitude) {
    const [lat0, lon0] = this.data.origin, k = Math.PI/180, R = 6371000;
    return [R*Math.cos(lat0*k)*(longitude-lon0)*k, -R*(latitude-lat0)*k];
  }
  setLocation(location) {
    const prev=this.location;
    this.location=validLocation(location)?location:null;
    if (this.location && (!prev || prev.latitude!==this.location.latitude || prev.longitude!==this.location.longitude)) this.centerOnLocation();
    this.updateLink(); this.draw();
  }
  // El círculo de referencia cambia de aspecto únicamente en ALERTA/ALERTA_MANUAL.
  // NORMAL, REFERENCIA, SIN_ENLACE y ERROR_SENSOR conservan la apariencia normal.
  setAlert(active) {
    const next=!!active; if(next===this.alert)return;
    this.alert=next; this.draw();
  }
  updateLink() {
    const p=this.location;
    if(!this.openLink)return;
    if(!p){this.openLink.hidden=true;return;}
    this.openLink.hidden=false;
    this.openLink.href=`https://www.google.com/maps/search/?api=1&query=${p.latitude},${p.longitude}`;
  }
  centerOnLocation() {
    if(!this.data||!this.location)return;
    this.center=this.project(this.location.latitude, this.location.longitude);
  }
  resetCenter() {
    this.metersPixel=1;
    this.center=this.data?[0, 0]:[0, 0];
    this.centerOnLocation();
  }
  zoomBy(factor) {
    this.metersPixel=Math.max(.25, Math.min(6, this.metersPixel*factor));
    this.draw();
  }
  center() {
    this.metersPixel=1;
    if(this.data&&this.location)this.centerOnLocation(); else this.center=[0, 0];
    this.draw();
  }
  draw() {
    const {ctx:c,width:w,height:h}=sizeCanvas(this.canvas);
    this.danger.hidden=true;
    if(w<10||h<10)return;
    const p=this.location;
    this.message.classList.remove('error');
    this.message.classList.toggle('map', !!this.data);
    if(!this.data){this.drawFallback(c,w,h,p);return;}
    const b=this.data.bounds, mpp=this.metersPixel, [cx,cy]=this.center;
    const s=(x,y)=>[(x-cx)/mpp+w/2,(y-cy)/mpp+h/2];
    c.fillStyle='#e9ece6';c.fillRect(0,0,w,h);
    const [bx0,by0]=s(b[0],b[1]),[bx1,by1]=s(b[2],b[3]);
    c.fillStyle='#f5f3ec';c.fillRect(bx0,by0,bx1-bx0,by1-by0);
    c.save();c.beginPath();c.rect(bx0,by0,bx1-bx0,by1-by0);c.clip();
    const path=f=>{c.beginPath();f.p.forEach((v,i)=>{const a=s(v[0],v[1]);i?c.lineTo(a[0],a[1]):c.moveTo(a[0],a[1]);});};
    // Parques, agua y edificios debajo de las calles.
    for(const f of this.data.features){
      if(f.k==='road')continue;
      path(f);c.closePath();
      c.fillStyle=f.k==='park'?'#cde2bd':f.k==='water'?'#a7d1e4':'#ddd8cc';c.fill();
      if(f.k==='building'){c.strokeStyle='#c8c1b3';c.lineWidth=.5;c.stroke();}
    }
    // Calles con borde y relleno: mismas jerarquías que el receptor.
    const roads=this.data.features.filter(f=>f.k==='road');
    for(const casing of [true,false])for(const f of roads){
      const major=MAJOR_ROADS.includes(f.t), foot=FOOT_ROADS.includes(f.t);
      path(f);c.lineWidth=(major?8:foot?2:4)+(casing?2:0);
      c.strokeStyle=casing?'#c9c5bb':major?'#f5d69a':foot?'#dfd5c6':'#fff';
      c.lineJoin='round';c.lineCap='round';c.stroke();
    }
    if(mpp<=2.2)this.drawRoadNames(c,roads,w,h,s);
    c.restore();
    // Marcador del nodo y su radio de referencia, a escala real del mapa.
    if(!p){this.message.textContent='Cartografía local cargada · esperando coordenadas';this.drawScale(c,w,h,mpp);return;}
    const [px,py]=this.project(p.latitude,p.longitude);
    const inside=px>=b[0]&&px<=b[2]&&py>=b[1]&&py<=b[3];
    if(!inside){
      const [x,y]=s(px,py);
      this.message.classList.add('error');
      this.message.textContent='Coordenadas fuera del extracto local';
      this.drawMarker(c,Math.max(18,Math.min(w-18,x)),Math.max(18,Math.min(h-18,y)),p,true);
      this.drawScale(c,w,h,mpp);
      return;
    }
    const [x,y]=s(px,py);
    this.drawMarker(c,x,y,p,false);
    this.message.textContent='Cartografía local · posición configurada, no GPS';
    this.drawScale(c,w,h,mpp);
  }
  drawFallback(c,w,h,p){
    c.fillStyle='#eff3f6';c.fillRect(0,0,w,h);c.strokeStyle='#dfe6ed';c.lineWidth=.6;
    for(let x=0;x<w;x+=26){c.beginPath();c.moveTo(x,0);c.lineTo(x,h);c.stroke();}for(let y=0;y<h;y+=26){c.beginPath();c.moveTo(0,y);c.lineTo(w,y);c.stroke();}
    this.attribution.textContent='Sin extracto cartográfico local. No se representa cobertura ni alcance.';
    if(p){this.drawMarker(c,w/2,h/2,p,false);this.message.textContent='No se pudo cargar la cartografía local · marcador centrado';}
    else this.drawInvalid(c,w,h,'Sin geometrías y sin coordenadas publicadas');
  }
  // Nombres de calles con halo blanco, sin repetir y sin tapar el marcador.
  drawRoadNames(c,roads,w,h,s){
    const boxes=[],names=new Set();
    c.font='11px system-ui';c.textAlign='center';c.textBaseline='middle';
    for(const f of roads){
      if(!f.n||names.has(f.n)||names.size>=14)continue;
      let best=null,longest=0;
      for(let i=1;i<f.p.length;i++){
        const a=s(f.p[i-1][0],f.p[i-1][1]),q=s(f.p[i][0],f.p[i][1]);
        const len=Math.hypot(q[0]-a[0],q[1]-a[1]);
        if(len>longest){longest=len;best=[(a[0]+q[0])/2,(a[1]+q[1])/2];}
      }
      const tw=c.measureText(f.n).width+8;
      if(!best||longest<Math.min(tw,80)||best[0]<tw/2||best[0]>w-tw/2||best[1]<22||best[1]>h-38)continue;
      const box=[best[0]-tw/2,best[1]-8,tw,16];
      if(boxes.some(o=>box[0]<o[0]+o[2]&&box[0]+tw>o[0]&&box[1]<o[1]+o[3]&&box[1]+16>o[1]))continue;
      boxes.push(box);names.add(f.n);
      c.strokeStyle='#fff';c.lineWidth=3;c.strokeText(f.n,...best);
      c.fillStyle='#5c615f';c.fillText(f.n,...best);
    }
  }
  // Marcador del nodo con su radio de referencia a escala. En ALERTA el mismo
  // radio se cubre con el indicador CSS rojo pulsante.
  drawMarker(c,x,y,p,clamped){
    const r=locationRadius(p),alert=this.alert;
    if(r){
      const rp=Math.max(10,r/this.metersPixel);
      if(alert)this.showDanger(x,y,rp);
      else{c.save();c.strokeStyle='#1346a070';c.setLineDash([4,4]);c.lineWidth=1.4;c.beginPath();c.arc(x,y,rp,0,Math.PI*2);c.stroke();c.restore();}
      c.fillStyle='#526177';c.font='9px system-ui';c.textAlign='center';
      c.fillText(`radio ${Math.round(r)} m`,x,Math.min(y+rp+13,this.canvas.clientHeight-8));
    }
    c.fillStyle=alert?'#dc2626':'#1346a0';c.beginPath();c.arc(x,y,7,0,Math.PI*2);c.fill();
    c.strokeStyle='#ffffff';c.lineWidth=2;c.stroke();
    c.fillStyle='#111827';c.font='bold 10px system-ui';c.textAlign='center';
    c.strokeStyle='#ffffff';c.lineWidth=3;
    const label=clamped?'posición fuera del extracto':`${p.latitude.toFixed(5)}, ${p.longitude.toFixed(5)}`;
    c.strokeText(label,x,y-14);c.fillText(label,x,y-14);
    c.textAlign='left';c.textBaseline='alphabetic';
  }
  // Posiciona y escala el pulso CSS sobre el marcador según el radio real.
  showDanger(x,y,rp){
    const size=Math.max(20,rp*2);
    this.danger.style.left=`${(this.canvas.offsetLeft||0)+x}px`;
    this.danger.style.top=`${(this.canvas.offsetTop||0)+y}px`;
    this.danger.style.width=`${size}px`;
    this.danger.style.height=`${size}px`;
    this.danger.hidden=false;
  }
  // Barra de escala y norte, como en el mapa del receptor.
  drawScale(c,w,h,mpp){
    c.font='bold 13px system-ui';c.textAlign='left';c.textBaseline='alphabetic';
    c.strokeStyle='#ffffff';c.lineWidth=3;c.strokeText('N ↑',w-40,h-14);
    c.fillStyle='#344a5d';c.fillText('N ↑',w-40,h-14);
    const desired=w*.22*mpp, base=10**Math.floor(Math.log10(desired));
    const options=[1,2,5,10].map(v=>v*base).filter(v=>v<=desired);
    const distance=options.length?options[options.length-1]:base;
    const px=distance/mpp;
    c.fillStyle='#ffffffdd';c.fillRect(8,h-38,px+20,32);
    c.strokeStyle='#344a5d';c.lineWidth=2;c.beginPath();c.moveTo(16,h-18);c.lineTo(16+px,h-18);c.stroke();
    c.font='11px system-ui';c.fillStyle='#344a5d';c.fillText(distance+' m',16,h-24);
  }
  // Fallo explícito de coordenadas: nunca se deja un hueco sin explicación.
  drawInvalid(c,w,h,text){
    this.message.classList.add('error');
    this.message.textContent=text;
    c.textAlign='center';c.fillStyle='#b91c1c';c.font='30px system-ui';c.fillText('⚠',w/2,h/2-8);
    c.font='10px system-ui';c.fillStyle='#8a2f2f';c.fillText('Coordenadas no válidas',w/2,h/2+14);
    c.textAlign='left';
  }
}
