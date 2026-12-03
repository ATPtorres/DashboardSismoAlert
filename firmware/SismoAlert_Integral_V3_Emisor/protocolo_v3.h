#pragma once
#include <stdint.h>
#include <math.h>
#include <cstring>
constexpr uint32_t FIRMA_V3=0x5349534D;
constexpr uint8_t CANAL=6;
constexpr uint32_t PERIODO_MS=250, VIGENCIA_MS=2500, Q_TOTAL=300;
constexpr float ENTRADA_G=0.12f, SALIDA_G=0.06f;
enum Tipo : uint8_t { DATO=1, EVENTO=2, ACK=3, INICIAR_QOS=4 };
enum EstadoSensor : uint8_t { REFERENCIA=0, NORMAL=1, ALERTA=2, ERROR_SENSOR=3 };
enum : uint32_t { Q_ACTIVA=1, Q_TERMINADA=2, EVENTO_SIN_ACK=4 };
struct Paquete {
  uint32_t firma=FIRMA_V3;
  uint16_t version=3;
  uint8_t tipo=DATO, estado=REFERENCIA;
  uint32_t arranque=0, secuencia=0, tiempoMs=0, nodo=1;
  int32_t latitudE7=-173977900, longitudE7=-661495400;
  uint32_t radioM=100;
  float ax=0,ay=0,az=0,gx=0,gy=0,gz=0,cambio=0;
  uint32_t muestrasReferencia=0, evento=0, sesionQos=0, indiceQos=0;
  uint32_t intentos=0, aceptadas=0, errores=0, erroresI2C=0;
  uint32_t flags=0, confirmado=0;
};
static_assert(sizeof(Paquete)==104,"Protocolo V3 debe ocupar 104 bytes");
inline bool validar(const Paquete &p) {
  if(p.firma!=FIRMA_V3||p.version!=3||p.tipo<DATO||p.tipo>INICIAR_QOS||p.estado>ERROR_SENSOR||!p.arranque||p.nodo!=1) return false;
  if(p.latitudE7 < -900000000 || p.latitudE7 > 900000000 || p.longitudE7 < -1800000000 || p.longitudE7 > 1800000000 || !p.radioM || p.radioM>10000) return false;
  if(!isfinite(p.ax)||!isfinite(p.ay)||!isfinite(p.az)||!isfinite(p.gx)||!isfinite(p.gy)||!isfinite(p.gz)||!isfinite(p.cambio)||p.cambio<0) return false;
  if(fabsf(p.ax)>2.1f||fabsf(p.ay)>2.1f||fabsf(p.az)>2.1f||fabsf(p.gx)>251||fabsf(p.gy)>251||fabsf(p.gz)>251||p.cambio>8)return false;
  return p.indiceQos<=Q_TOTAL && p.intentos<=Q_TOTAL && p.aceptadas<=p.intentos && p.errores<=p.intentos && p.muestrasReferencia<=40;
}
struct Detector {
  uint8_t estado=REFERENCIA;
  uint32_t n=0, altas=0, bajas=0;
  double suma[6]={}, cuadrados[6]={};
  float base[6]={}, cambio=0;
  void reiniciar() { estado=REFERENCIA;n=altas=bajas=0;cambio=0;memset(suma,0,sizeof(suma));memset(cuadrados,0,sizeof(cuadrados)); }
  void fallo() { reiniciar();estado=ERROR_SENSOR; }
  void muestra(const float *v) {
    if(estado==ERROR_SENSOR) reiniciar();
    if(estado==REFERENCIA) {
      for(int i=0;i<6;i++){suma[i]+=v[i];cuadrados[i]+=(double)v[i]*v[i];}
      if(++n==40) {
        bool estable=true;
        for(int i=0;i<6;i++){base[i]=suma[i]/n;double var=cuadrados[i]/n-(suma[i]/n)*(suma[i]/n);if(sqrt(fmax(0.0,var))>(i<3?0.02:3.0))estable=false;}
        if(estable)estado=NORMAL;else reiniciar();
      }
      return;
    }
    float x=v[0]-base[0],y=v[1]-base[1],z=v[2]-base[2];cambio=sqrtf(x*x+y*y+z*z);
    if(estado==NORMAL) {altas=cambio>=ENTRADA_G?altas+1:0;if(altas>=2){estado=ALERTA;bajas=0;}}
    else {bajas=cambio<=SALIDA_G?bajas+1:0;if(bajas>=8){estado=NORMAL;altas=0;}}
  }
};
struct Medicion {
  uint32_t sesion=0,arranque=0,unicos=0,duplicados=0;
  bool vistos[Q_TOTAL]={}, invalida=false;
  int32_t sumaRSSI=0;int minimo=127,maximo=-128;
  void nueva(uint32_t s,uint32_t b){*this=Medicion();sesion=s;arranque=b;}
  void recibir(const Paquete &p,int rssi){
    if(p.sesionQos!=sesion||!sesion)return;
    if(p.arranque!=arranque){invalida=true;return;}
    if(p.estado==ERROR_SENSOR)invalida=true;
    if(!p.indiceQos||p.indiceQos>Q_TOTAL)return;
    uint32_t i=p.indiceQos-1;if(vistos[i]){duplicados++;return;}
    vistos[i]=true;unicos++;sumaRSSI+=rssi;
    if(rssi<minimo)minimo=rssi;if(rssi>maximo)maximo=rssi;
  }
};
