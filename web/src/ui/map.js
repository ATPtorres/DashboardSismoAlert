import {sizeCanvas} from './chart.js';
import {validLocation, locationRadius} from '../domain/state.js';
export class LocalMap {
  constructor(canvas, message, attribution) {
    Object.assign(this, {canvas, message, attribution, zoom:1, dx:0, dy:0, location:null, data:null, alert:false});
    this.danger=document.createElement('div');
    this.danger.className='map-danger-zone';this.danger.hidden=true;this.danger.setAttribute('aria-hidden','true');
    canvas.parentElement.append(this.danger);
    canvas.addEventListener('pointerdown', e => { this.drag = [e.clientX,e.clientY,this.dx,this.dy]; canvas.setPointerCapture(e.pointerId); });
    canvas.addEventListener('pointermove', e => { if(this.drag) { this.dx=this.drag[2]+e.clientX-this.drag[0]; this.dy=this.drag[3]+e.clientY-this.drag[1]; this.draw(); } });
    canvas.addEventListener('pointerup', () => this.drag=null); canvas.addEventListener('pointercancel', () => this.drag=null);
  }
  async load() {
    try {
      const r = await fetch('assets/map/local-map.json'); if (!r.ok) throw new Error(); const data = await r.json();
      if (!Array.isArray(data.bounds) || data.bounds.length !== 4 || !data.bounds.every(Number.isFinite) || !Array.isArray(data.lines) || data.lines.length > 10000 || !data.source || !data.license) throw new Error();
      if (data.lines.length) { this.data=data; this.attribution.textContent='© OpenStreetMap contributors · '+data.license; }
    } catch { this.data=null; } this.draw();
  }
  setLocation(location) { this.location=validLocation(location)?location:null; this.draw(); }
  // El círculo de cobertura cambia de aspecto únicamente en ALERTA/ALERTA_MANUAL.
  // NORMAL, REFERENCIA, SIN_ENLACE y ERROR_SENSOR conservan la apariencia actual.
  // La animación pulsante vive en CSS (.map-danger-zone), no en el canvas.
  setAlert(active) {
    const next=!!active; if(next===this.alert)return;
    this.alert=next; this.draw();
  }
  zoomBy(factor) { this.zoom=Math.max(.5,Math.min(8,this.zoom*factor)); this.draw(); }
  center() { this.dx=0;this.dy=0;this.zoom=1;this.draw(); }
  draw() {
    const {ctx:c,width:w,height:h}=sizeCanvas(this.canvas);
    this.danger.hidden=true;
    if(w<10)return;
    c.fillStyle='#eff3f6';c.fillRect(0,0,w,h);c.strokeStyle='#dfe6ed';c.lineWidth=.6;
    for(let x=0;x<w;x+=26){c.beginPath();c.moveTo(x,0);c.lineTo(x,h);c.stroke();}for(let y=0;y<h;y+=26){c.beginPath();c.moveTo(0,y);c.lineTo(w,y);c.stroke();}
    c.textAlign='left';
    const p=this.location;
    this.message.classList.remove('error');
    // Sin extracto OSM el marcador se dibuja igual, centrado, con sus coordenadas:
    // el recuadro nunca queda vacío.
    if(!this.data){
      if(p){this.drawMarker(c,w/2,h/2,p);this.message.textContent='Sin extracto OSM · marcador centrado en la posición publicada';}
      else this.drawInvalid(c,w,h,'Sin geometrías y sin coordenadas publicadas');
      return;
    }
    const [west,south,east,north]=this.data.bounds;
    const project=([lon,lat])=>[(lon-(west+east)/2)/(east-west)*w*this.zoom+w/2+this.dx,((north+south)/2-lat)/(north-south)*h*this.zoom+h/2+this.dy];
    c.strokeStyle='#a5b8cc';c.lineWidth=2;
    for(const line of this.data.lines){if(!Array.isArray(line))continue;c.beginPath();line.slice(0,5000).forEach((p,i)=>{if(!Array.isArray(p)||p.length!==2||!p.every(Number.isFinite))return;const [x,y]=project(p);i?c.lineTo(x,y):c.moveTo(x,y)});c.stroke();}
    if(!p){this.drawInvalid(c,w,h,'Sin coordenadas publicadas');return;}
    if(p.longitude<west||p.longitude>east||p.latitude<south||p.latitude>north){this.drawInvalid(c,w,h,'Coordenadas fuera del extracto local');return;}
    const [x,y]=project([p.longitude,p.latitude]);
    this.drawMarker(c,x,y,p);
    this.message.textContent='Posición configurada · no GPS';
  }
  // Marcador del nodo con coordenadas y, si el firmware la informa, el radio de referencia.
  // En ALERTA/ALERTA_MANUAL el mismo radio (mismo centro y tamaño) se cubre con el
  // indicador CSS rojo; el canvas conserva el marcador y las coordenadas.
  drawMarker(c,x,y,p){
    const r=locationRadius(p),alert=this.alert;
    if(alert)this.showDanger(x,y);
    else if(r){c.save();c.strokeStyle='#1346a070';c.setLineDash([4,4]);c.lineWidth=1.4;c.beginPath();c.arc(x,y,34,0,Math.PI*2);c.stroke();c.restore();}
    if(r){c.fillStyle='#526177';c.font='9px system-ui';c.textAlign='center';c.fillText(`radio ${Math.round(r)} m · sin escala cartográfica`,x,y+49);}
    c.fillStyle=alert?'#dc2626':'#1346a0';c.beginPath();c.arc(x,y,7,0,Math.PI*2);c.fill();
    c.strokeStyle='#ffffff';c.lineWidth=2;c.stroke();
    c.fillStyle='#111827';c.font='10px system-ui';c.textAlign='center';
    c.fillText(`${p.latitude.toFixed(5)}, ${p.longitude.toFixed(5)}`,x,y-14);
    c.textAlign='left';
  }
  // Posiciona el círculo CSS sobre el centro real del marcador (radio visual 34 px).
  showDanger(x,y){
    this.danger.style.left=`${(this.canvas.offsetLeft||0)+x}px`;
    this.danger.style.top=`${(this.canvas.offsetTop||0)+y}px`;
    this.danger.hidden=false;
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
