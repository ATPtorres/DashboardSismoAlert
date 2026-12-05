#include <WiFi.h>
#include <esp_now.h>
#include <esp_wifi.h>
#include <Wire.h>
#include <Preferences.h>
#include "claves_enlace.h"
#include "protocolo_v3.h"
const uint8_t MPU=0x68;
const uint8_t MAC_RECEPTOR[6]={0x5C,0x01,0x3B,0xB8,0x0E,0xF0};
// Configuracion de DEMOSTRACION. Se guarda una sola vez en este espacio NVS.
// Cambiar estas constantes no sobrescribe una configuracion ya almacenada.
uint32_t idNodo = 1, radioReferenciaM = 100;
int32_t latitudE7 = -173977900, longitudE7 = -661495400;

bool cargarUbicacion() {
  Preferences p;
  if (!p.begin("sa_geo_v2", false)) { Serial.println("ERROR al abrir memoria de ubicacion"); return false; }
  bool nueva = !p.getBool("lista", false);
  if (nueva) {
    bool ok = p.putUInt("nodo", idNodo) == 4;
    ok = (p.putInt("lat", latitudE7) == 4) && ok;
    ok = (p.putInt("lon", longitudE7) == 4) && ok;
    ok = (p.putUInt("radio", radioReferenciaM) == 4) && ok;
    if (!ok || p.putBool("lista", true) != sizeof(bool)) {
      p.end(); Serial.println("ERROR al guardar ubicacion"); return false;
    }
  }
  idNodo = p.getUInt("nodo", 0);
  latitudE7 = p.getInt("lat", INT32_MAX);
  longitudE7 = p.getInt("lon", INT32_MAX);
  radioReferenciaM = p.getUInt("radio", 0);
  p.end();
  if (idNodo != 1 || latitudE7 < -900000000 || latitudE7 > 900000000 ||
      longitudE7 < -1800000000 || longitudE7 > 1800000000 ||
      radioReferenciaM == 0 || radioReferenciaM > 10000) {
    Serial.println("ERROR: ubicacion almacenada no valida"); return false;
  }
  Serial.println(nueva ? "UBICACION GUARDADA EN MEMORIA" : "UBICACION RECUPERADA DE MEMORIA");
  Serial.printf("Nodo: %lu | Latitud: %.5f | Longitud: %.5f | Radio de referencia: %lu m\n",
    (unsigned long)idNodo, latitudE7/10000000.0, longitudE7/10000000.0,
    (unsigned long)radioReferenciaM);
  Serial.println("Coordenadas de demostracion, no posicion GPS. Radio solo de referencia visual.");
  return true;
}

bool escribir(uint8_t registro, uint8_t valor) {
  Wire.beginTransmission(MPU);
  Wire.write(registro);
  Wire.write(valor);
  uint8_t resultado = Wire.endTransmission();
  if (resultado != 0) {
    Serial.printf("ERROR I2C al escribir 0x%02X: %u\n", registro, resultado);
    return false;
  }
  return true;
}

bool leer(uint8_t registro, uint8_t *datos, size_t cantidad) {
  Wire.beginTransmission(MPU);
  Wire.write(registro);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(MPU, cantidad, true) != cantidad) {
    while (Wire.available()) Wire.read();
    return false;
  }
  for (size_t i = 0; i < cantidad; i++) datos[i] = Wire.read();
  return true;
}

int16_t entero16(const uint8_t *datos) {
  return (int16_t)(((uint16_t)datos[0] << 8) | datos[1]);
}


struct Entrada { Paquete p; };
QueueHandle_t cola=nullptr;
bool listo=false,sensorOK=false;
volatile bool radioOcupada=false;
Detector detector;
Paquete actual;
uint32_t arranque=0,secuencia=0,ultimaMuestra=0,ultimoReintentoSensor=0;
uint32_t i2cErrores=0,eventoSiguiente=0,confirmado=0,eventosSinAck=0;
Paquete eventos[8];uint8_t cabeza=0,cantidad=0,intentosEvento=0;
uint32_t ultimoEnvioEvento=0;
uint32_t sesion=0,indice=0,intentos=0,aceptadas=0,errores=0;
bool midiendo=false,terminada=false;
void enviado(const esp_now_send_info_t *,esp_now_send_status_t){radioOcupada=false;}
esp_err_t enviar(const Paquete &p){
  if(radioOcupada)return ESP_ERR_ESPNOW_NO_MEM;
  radioOcupada=true;
  esp_err_t e=esp_now_send(MAC_RECEPTOR,(const uint8_t*)&p,sizeof(p));
  if(e!=ESP_OK)radioOcupada=false;
  return e;
}
void recibido(const esp_now_recv_info_t *info,const uint8_t *datos,int longitud){
  if(!info||!datos||!cola||longitud!=sizeof(Paquete)||memcmp(info->src_addr,MAC_RECEPTOR,6))return;
  Entrada r;memcpy(&r.p,datos,sizeof(r.p));
  if(validar(r.p)&&(r.p.tipo==ACK||r.p.tipo==INICIAR_QOS))xQueueSend(cola,&r,0);
}
bool iniciarSensor(){
  uint8_t id=0;
  if(!leer(0x75,&id,1)||id!=0x68){Serial.println("ERROR SENSOR: no responde WHO_AM_I 0x68");return false;}
  if(!escribir(0x6B,0x01))return false;
  delay(20);
  bool ok=escribir(0x6C,0)&&escribir(0x1A,3)&&escribir(0x19,9)&&escribir(0x1B,0)&&escribir(0x1C,0);
  if(ok)Serial.println("SENSOR LISTO. Mantener inmovil durante 40 muestras.");
  return ok;
}
void nuevoEvento(){
  Paquete p=actual;p.tipo=EVENTO;p.evento=++eventoSiguiente;
  actual.evento=eventoSiguiente;
  if(cantidad==8){eventosSinAck++;Serial.println("COLA EVENTOS LLENA: evento no encolado");return;}
  eventos[(cabeza+cantidad)%8]=p;cantidad++;
  Serial.printf("EVENTO %lu | estado=%u | pendiente de ACK\n",(unsigned long)p.evento,p.estado);
}
void gestionarEntradas(){
  Entrada r;
  while(xQueueReceive(cola,&r,0)==pdTRUE){
    const Paquete &p=r.p;if(p.arranque!=arranque)continue;
    if(p.tipo==ACK && cantidad && p.evento==eventos[cabeza].evento){
      confirmado=p.evento;cabeza=(cabeza+1)%8;cantidad--;intentosEvento=0;ultimoEnvioEvento=0;
      Serial.printf("ACK APLICACION recibido | evento=%lu\n",(unsigned long)confirmado);
    }
    if(p.tipo==INICIAR_QOS && p.sesionQos && p.sesionQos!=sesion && !midiendo && sensorOK && detector.estado==NORMAL){
      sesion=p.sesionQos;indice=intentos=aceptadas=errores=0;midiendo=true;terminada=false;
      Serial.printf("QOS INICIADA DESDE PANEL | sesion=%lu | 300 solicitudes\n",(unsigned long)sesion);
    }
  }
}
void gestionarEventos(){
  if(!cantidad||radioOcupada)return;
  uint32_t ahora=millis();
  if(ahora-eventos[cabeza].tiempoMs>2000){eventosSinAck++;cabeza=(cabeza+1)%8;cantidad--;intentosEvento=0;ultimoEnvioEvento=0;Serial.println("EVENTO VENCIDO: no se retransmite un estado antiguo");return;}
  if(intentosEvento && ahora-ultimoEnvioEvento<400)return;
  if(intentosEvento>=4){
    Serial.printf("SIN ACK tras 4 intentos | evento=%lu\n",(unsigned long)eventos[cabeza].evento);
    eventosSinAck++;cabeza=(cabeza+1)%8;cantidad--;intentosEvento=0;ultimoEnvioEvento=0;return;
  }
  esp_err_t e=enviar(eventos[cabeza]);intentosEvento++;ultimoEnvioEvento=ahora;
  Serial.printf("ENVIO EVENTO %lu | intento=%u | %s\n",(unsigned long)eventos[cabeza].evento,intentosEvento,esp_err_to_name(e));
}
void setup(){
  Serial.begin(115200);delay(1200);
  Serial.println("=== SISMOALERT INTEGRAL V3 EMISOR | paquete 104 bytes ===");
  arranque=esp_random();if(!arranque)arranque=1;
  if(!cargarUbicacion())return;
  cola=xQueueCreate(16,sizeof(Entrada));if(!cola)return;
  if(!WiFi.mode(WIFI_STA))return;delay(100);
  if(esp_wifi_set_channel(CANAL,WIFI_SECOND_CHAN_NONE)!=ESP_OK||esp_now_init()!=ESP_OK||esp_now_set_pmk(PMK_ENLACE)!=ESP_OK)return;
  esp_now_peer_info_t peer={};memcpy(peer.peer_addr,MAC_RECEPTOR,6);peer.channel=CANAL;peer.ifidx=WIFI_IF_STA;peer.encrypt=true;memcpy(peer.lmk,LMK_ENLACE,16);
  if(esp_now_add_peer(&peer)!=ESP_OK||esp_now_register_recv_cb(recibido)!=ESP_OK||esp_now_register_send_cb(enviado)!=ESP_OK)return;
  if(Wire.begin(21,22)){Wire.setClock(100000);Wire.setTimeOut(50);sensorOK=iniciarSensor();}
  if(!sensorOK)detector.fallo();
  actual.arranque=arranque;actual.nodo=idNodo;actual.latitudE7=latitudE7;actual.longitudE7=longitudE7;actual.radioM=radioReferenciaM;
  actual.estado=detector.estado;actual.tiempoMs=millis();
  if(!sensorOK)nuevoEvento();
  listo=true;ultimaMuestra=millis();ultimoReintentoSensor=millis();
  Serial.printf("EMISOR V3 LISTO | CCMP | arranque=%lu | diagnostico remoto activo\n",(unsigned long)arranque);
}
void loop(){
  if(!listo){delay(100);return;}
  gestionarEntradas();
  uint32_t ahora=millis();
  if(ahora-ultimaMuestra>=PERIODO_MS && !radioOcupada){
    ultimaMuestra=ahora;uint8_t antes=detector.estado;
    if(!sensorOK && ahora-ultimoReintentoSensor>=5000){ultimoReintentoSensor=ahora;sensorOK=iniciarSensor();}
    uint8_t bytes[14];
    if(sensorOK){
      if(!leer(0x3B,bytes,14)){sensorOK=false;i2cErrores++;detector.fallo();}
      else {
        float v[6]={entero16(bytes)/16384.0f,entero16(bytes+2)/16384.0f,entero16(bytes+4)/16384.0f,entero16(bytes+8)/131.0f,entero16(bytes+10)/131.0f,entero16(bytes+12)/131.0f};
        detector.muestra(v);actual.ax=v[0];actual.ay=v[1];actual.az=v[2];actual.gx=v[3];actual.gy=v[4];actual.gz=v[5];
      }
    }
    actual.tipo=DATO;actual.secuencia=++secuencia;actual.tiempoMs=millis();actual.estado=detector.estado;
    actual.cambio=detector.cambio;actual.muestrasReferencia=detector.n;actual.erroresI2C=i2cErrores;
    if(antes!=detector.estado){Serial.printf("ESTADO SENSOR %u\n",detector.estado);nuevoEvento();}
    actual.evento=eventoSiguiente;actual.confirmado=confirmado;
    actual.sesionQos=sesion;actual.indiceQos=0;
    if(midiendo){actual.indiceQos=++indice;intentos++;}
    actual.intentos=intentos;actual.aceptadas=aceptadas;actual.errores=errores;
    actual.flags=(midiendo?Q_ACTIVA:0)|(terminada?Q_TERMINADA:0)|(eventosSinAck?EVENTO_SIN_ACK:0);
    esp_err_t e=enviar(actual);
    if(midiendo){if(e==ESP_OK)aceptadas++;else errores++;if(indice==Q_TOTAL){midiendo=false;terminada=true;Serial.printf("QOS TERMINADA %lu | intentos=%lu aceptadas=%lu errores=%lu\n",(unsigned long)sesion,(unsigned long)intentos,(unsigned long)aceptadas,(unsigned long)errores);}}
    Serial.printf("TX #%lu | estado=%u cambio=%.4f g | %s\n",(unsigned long)secuencia,actual.estado,actual.cambio,esp_err_to_name(e));
  } else if(ahora-ultimaMuestra>=40 && PERIODO_MS-(ahora-ultimaMuestra)>30) gestionarEventos();
  delay(1);
}
