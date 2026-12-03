# SismoAlert Integral V3 — instalación y comprobación

Esta pareja agrega diagnóstico remoto del MPU6050, QoS desde el panel, historial CSV, gráfica y confirmación de eventos críticos. Está preparada para tus dos ESP32 con core Espressif 3.3.12 y selección ESP32 Dev Module. Conserva canal 6, MAC de la pareja, claves CCMP, cableado, red SismoAlert_Offline, contraseña Wi-Fi SismoAlert2026, ubicación almacenada y mapa offline.

## Cambios que debes conocer

- **Ambas placas necesitan V3.** El protocolo pasa de mensajes de 56 a **104 bytes**, versión 3. Una placa C1/Q1 no interpreta V3. Los ensayos anteriores siguen siendo evidencia de su versión; hay que medir de nuevo esta pareja.
- La referencia y la decisión de movimiento pasan al emisor para generar eventos que el receptor puede confirmar. Se mantienen los parámetros provisionales: 40 muestras estables; entrada 0,12 g durante dos muestras; salida 0,06 g durante ocho muestras; envío nominal cada 250 ms. Esto no constituye ajuste o calibración terminados.
- El receptor conserva LEDs, buzzer, supervisión, panel y mapa. La alarma física depende de paquetes recientes y no del navegador. Al reiniciar solo el receptor, la referencia puede seguir lista en el emisor: no necesariamente verás una nueva toma de diez segundos.
- Al faltar el sensor, el emisor conserva la radio y envía **ERROR_SENSOR**. SIN_ENLACE queda reservado para ausencia de mensajes vigentes. La interfaz oculta los ejes cuando no son válidos. Se intenta recuperar la lectura del MPU6050 cada cinco segundos; reconecta el cableado únicamente con el emisor apagado.
- Los cambios de estado son eventos con identificador de arranque y número. El emisor intenta enviarlos hasta cuatro veces, con separación de 400 ms; los eventos que superan dos segundos vencen. Hay una cola de ocho eventos. El receptor deduplica, procesa y responde ACK; el emisor confirma por serial y lo informa en la telemetría. Las pérdidas de ACK no multiplican el registro del mismo evento. Un evento anterior a un estado ya aplicado no vuelve a activar una alarma antigua.
- Un ACK acredita recepción por la aplicación receptora, no que una persona vio el aviso ni que el buzzer funciona físicamente. Si se agotan los intentos, aparece una advertencia; no hay entrega garantizada con el receptor apagado o fuera de alcance. El evento puede llegar y perderse su ACK: “sin ACK” no prueba por sí solo que no llegó.

## 1. Cargar los programas

1. Conserva C1/Q1 como respaldo. Extrae ambos ZIP en carpetas separadas. Abre cada .ino dentro de su carpeta y conserva sus .h; las dos copias de protocolo_v3.h y las claves de esta pareja deben coincidir. No publiques claves_enlace.h.
2. Carga primero **SismoAlert_Integral_V3_Receptor** y después **SismoAlert_Integral_V3_Emisor**, con ESP32 Dev Module. Comprueba el puerto al cambiar de placa. No es necesario borrar la memoria de las placas.
3. Alimenta ambos y mantén inmóvil el sensor ya fijado durante las 40 muestras de referencia. Abre http://192.168.4.1/?v=3 desde SismoAlert_Offline, con datos móviles desactivados como antes. Debe decir **Panel Integral V3**.
4. Comprueba NORMAL, verde, datos y mapa. Mueve suavemente la base para comprobar rojo, buzzer, aviso y círculo. Al estabilizarla debe volver a NORMAL.

## 2. Diagnóstico de sensor

Con el receptor encendido, apaga y desconecta el emisor de todas sus fuentes. Separa completamente el MPU6050 y arranca el emisor. El panel debe indicar **Falla del sensor**, con radio del emisor presente, rojo intermitente y buzzer apagado. Los ejes deben aparecer sin valores válidos.

Apaga y desconecta nuevamente el emisor, restituye VCC–3V3, GND–GND, SDA–21 y SCL–22 y cualquier conexión auxiliar previa. Enciende y deja inmóvil la base. Debe recuperar referencia, datos y NORMAL. Esta prueba no requiere desconectar cables en caliente.

## 3. QoS desde el panel

1. Establece reposo y NORMAL. Carga el mapa y mantén el panel visible. Anota distancia, obstáculos y disposición. Guarda el resultado anterior si lo necesitas: se conserva solo la última prueba.
2. Pulsa **Iniciar prueba de 300 mensajes**. El receptor crea una sesión y pide al emisor que mida 300 solicitudes; no debes reiniciar las placas ni copiar registros seriales para calcular la entrega.
3. Espera aproximadamente 75 segundos más el cierre de tres segundos. La prueba termina cuando llega el resumen del emisor y se cierra el margen de llegadas retrasadas. Si se pierde el resumen, el emisor lo repite en sus mensajes siguientes; hay un límite de 120 segundos para completar el proceso.
4. La interfaz muestra únicos, intentos reales, PDR y RSSI. Descarga el CSV. Incluye sesión, arranque del emisor, fase, validez, errores, duplicados, descartes, RSSI e índices no observados. Los índices 1–300 son propios de la prueba; no son las secuencias globales de telemetría.
5. Una prueba INCOMPLETA o marcada INVÁLIDA no debe presentarse como ensayo aprobado. Reiniciar el emisor durante una prueba la interrumpe. Un error del sensor la marca inválida. Las pruebas parciales no muestran una PDR final.
6. Repite tres veces por condición. El denominador corresponde solo a solicitudes de telemetría; eventos, ACK y comandos son tráfico adicional, no se suman a esos 300. No se añaden reintentos de aplicación a la telemetría medida.

El último resultado completo se guarda en NVS, si la memoria está disponible. Tras reiniciar el receptor se etiqueta como resultado anterior recuperado; su sesión lo distingue de una nueva prueba. Descarga cada resultado y anota las condiciones externas: el CSV no mide ni deduce distancia u obstáculos.

## 4. Historial y gráfica

- El receptor conserva un anillo de **64 eventos**: arranques, estados, eventos recibidos y comienzo/fin/interrupción de QoS. Cuando se llena, reemplaza los más antiguos. Los eventos recibidos se distinguen por arranque del emisor y número.
- El historial se copia a memoria cada 30 segundos si hay cambios. Un corte puede perder eventos aún no guardados. Si NVS no está disponible, el panel avisa que el historial es volátil. Descarga CSV para conservar evidencia. Los tiempos son milisegundos desde cada arranque, identificados por su sesión; no son fechas/horas UTC.
- La lista se actualiza cada diez segundos o con su botón. El CSV conserva los identificadores de arranque para ordenar los registros sin confundir sesiones.
- La gráfica del navegador conserva hasta 240 muestras y muestra el cambio de aceleración y los dos umbrales. Solicita las últimas ocho muestras en cada actualización del panel. Si hay pérdidas o el navegador se retrasa, deja cortes en lugar de unir datos ausentes. Se pausa si falta el sensor o el enlace. Al recargar se pierde la gráfica anterior; no es un registro completo de aceleración.

## 5. Confirmaciones de eventos

1. Con ambos operativos y la referencia lista, provoca movimiento suave de la base. En el monitor del emisor debe aparecer EVENTO y después **ACK APLICACION recibido**. En el panel deben avanzar el evento generado y el ACK recibido por el emisor.
2. Comprueba la alarma física y el historial: un mismo evento retransmitido no debe generar múltiples filas EVENTO_RECIBIDO.
3. Prueba negativa opcional: una vez establecida la referencia, apaga solo el receptor y provoca movimiento de la base con el emisor aún alimentado y su serial abierto. Deben agotarse los intentos o vencer el evento; no debe aparecer un ACK falso. Restaura el receptor y comprueba la operación normal. Un evento ya vencido no se entregará retroactivamente como alerta actual.

## Alcance de las verificaciones antes de entrega

Los programas se comprueban por compilación para ESP32 3.3.12, pruebas del núcleo compartido de detección/conteo y pruebas del panel con respuestas simuladas. Estas comprobaciones no sustituyen las pruebas físicas de V3. Deben repetirse los controles de radio, sensor, alarma, reinicios, QoS y tiempo de respuesta en los equipos reales antes de incorporar nuevos resultados al informe.

Se conserva el aviso de detección experimental de vibraciones: no confirma sismos, epicentros ni zonas de daño. La fijación fue confirmada por el usuario; el ajuste y validación de detección siguen pendientes.
