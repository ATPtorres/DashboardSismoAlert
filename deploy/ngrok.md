# Pruebas remotas con ngrok

Este perfil publica temporalmente el Dashboard y su API por HTTPS, y enruta
`/ws` al relay WebSocket por el mismo dominio. El proxy valida los certificados
internos contra la CA local; no desactiva la verificación TLS. No expone los
puertos internos de Apache ni del WebSocket al host.

## Preparar el túnel

1. En tu cuenta de ngrok, obtén el authtoken y el hostname asignado. No pegues el
   authtoken en el chat ni lo guardes en un archivo versionado.
2. Desde la raíz del proyecto, ejecuta:

   ```bash
   ./tools/ngrok-up.sh
   ```

   La primera ejecución crea `.local/ngrok.env` con permisos privados y se
   detiene para que agregues `NGROK_AUTHTOKEN` y `NGROK_DOMAIN`. El dominio es
   solo el hostname, por ejemplo `nombre-asignado.ngrok-free.app`, sin `https://`
   ni ruta. El archivo está dentro de `.local/`, que Git ignora.
3. Vuelve a ejecutar `./tools/ngrok-up.sh`. El script prepara los certificados
   locales, inicia/migra el Dashboard, arranca el proxy y el agente ngrok y
   verifica `https://<dominio>/api/public/status`.
4. Abre `https://<dominio>` para el Dashboard. El acceso administrativo sigue
   protegido por el login existente.

Para detener el túnel:

```bash
./tools/ngrok-down.sh
```

El script detiene el agente y el proxy, y vuelve a aplicar la configuración
local del Dashboard/WebSocket. Los volúmenes de datos se conservan.

## Conectar el móvil

Compila un APK ya configurado para el dominio de tu cuenta:

```bash
./tools/build-ngrok-apk.sh
```

El APK se genera en `mobile/build/app/outputs/flutter-apk/app-release.apk`.
Instálalo en el teléfono y comprueba la URL en **Info → Servidor**. Si
actualizas una instalación existente, su URL guardada tiene prioridad: cámbiala
en **Info → Cambiar servidor** si aún apunta al servidor anterior. Para que el
WebSocket funcione por el túnel, usa el APK de este script (configura WSS en el
puerto público 443); un APK previo puede seguir consultando por sondeo, pero
podría no conectar el WebSocket.

La app consulta el estado cada cinco segundos y usa WSS para acelerar las
actualizaciones mientras está abierta. Para notificaciones con la app en
segundo plano o terminada también se necesita configurar Firebase/FCM en el
servidor y en Android; ngrok no sustituye esa configuración. Consulta
[`../mobile/MANUAL_COMPILACION.md`](../mobile/MANUAL_COMPILACION.md).

## Alcance y seguridad

- El endpoint de estado es público por diseño y el dominio del túnel es
  accesible desde Internet. Cualquiera que conozca la URL puede consultar el
  estado; no uses datos reales sensibles ni compartas el enlace durante estas
  pruebas.
- Usa el túnel solo de forma temporal y detenlo al terminar. No es una
  configuración de producción ni un canal certificado de alertas de emergencia.
- El agente ngrok tiene el inspector HTTP desactivado. No introduzcas secretos
  en URLs ni en el contenido del Dashboard.
- El móvil necesita conexión a Internet para el túnel. El respaldo Softapp por
  Wi-Fi directo del ESP32 es una modalidad separada y requiere apagar los datos
  móviles según las instrucciones de la app.
