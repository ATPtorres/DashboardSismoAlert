# SismoAlert Offline

Panel local de vibraciones en español, sin dependencias de red en el navegador. HTML/CSS/JavaScript modular y Canvas; API PHP 8.4.14/PDO; MySQL 8.4.7/InnoDB. Dos roles: **USUARIO** y **ADMINISTRADOR**, con autorización efectiva por sector.

> Monitor experimental de vibraciones. No predice terremotos ni sustituye las alertas oficiales.

## Estado de la entrega

Implementados y probados: frontend adaptable, estados independientes y caducidad, demostración explícita, sesiones HTTPS, cuentas/sectores/revocación, protección concurrente del último administrador, configuración versionada, auditoría, historial con filtros por tipo/fecha y exportación CSV/JSON, gráficas de escala adaptativa, ingesta transaccional e idempotente, índices de retención y auditoría de bajo volumen, copias/restauración de prueba y empaquetado de recursos estáticos.

**Integración de hardware V3:** el adaptador de esta rama está preparado para el firmware externo SismoAlert Integral V3. El usuario confirma que el emisor, el receptor y la comunicación ESP-NOW ya fueron validados físicamente. El repositorio no copia ni modifica esos sketches: un recolector PHP en el PC consulta `http://192.168.4.1/api/estado`, registra secuencias reales en MySQL y alimenta el dashboard autenticado. El panel web que ya sirve el receptor permanece independiente. La ejecución real todavía requiere aprovisionar el token local, configurar XAMPP y mantener el recolector activo. Véase [guía XAMPP + ESP32](xampp/README.md) y [notas de integración](docs/integration-notes.md).

## Inicio local

Requisitos: Docker Engine + Compose ≥2.24.4, Bash, Python 3, OpenSSL, curl y Node ≥22 (probado con Node 24.22.1). No se requieren PHP/MySQL en el host. Imágenes fijadas por digest en Dockerfile/Compose; dependencias JS de pruebas fijadas en package-lock.json.

```sh
npm ci --cache .local/npm
./tools/setup.sh
./tools/admin.sh bootstrap mi-administrador
```

El último comando solicita una contraseña propia sin mostrarla y solo funciona cuando no existen cuentas. No hay cuenta universal ni registro público. La instalación genera credenciales aleatorias en `.local/runtime.env` y una CA/certificado de **desarrollo** en `.local/tls`. Estos archivos están excluidos de Git. No publicar, copiar a documentación ni compartir claves privadas.

El servidor escucha HTTPS en loopback, puerto 8443; la CA de desarrollo es `.local/tls/ca.crt`. Instale únicamente ese certificado público en el almacén de confianza del navegador de pruebas. No desactive TLS. La interfaz HTTP del puerto 8080 no acepta API ni credenciales. MySQL no publica puertos al host; su red Docker es interna y solo compartida con la API. La cuenta de ejecución tiene SELECT/INSERT/UPDATE/DELETE, no DDL. La instalación/migración usa una cuenta de operador distinta.

`tools/setup.sh` puede repetirse: conserva secretos, certificados, cuentas e historial; aplica la migración inicial 001 y aplica 002 una sola vez según `schema_migrations`. No borre volúmenes para actualizar. Renueve certificados antes de expirar (90 días para el de desarrollo).

## Inicio rápido con XAMPP (Windows)

Si prefieres Apache y MariaDB tradicionales, coloca el repositorio en `C:\\xampp\\htdocs\\DashboardSismoAlert`, inicia Apache y MySQL desde el panel de XAMPP, importa `xampp/install.sql` en phpMyAdmin, copia `backend/config/xampp.example.php` como `backend/config/xampp.local.php` y crea el primer administrador con el procedimiento de [instalación XAMPP](xampp/README.md). Después abre `http://localhost/DashboardSismoAlert/`. Este modo HTTP está limitado a localhost y no debe exponerse a la red.

## Demostración explícita

Desactivada por defecto. Para habilitarla exclusivamente en desarrollo:

```sh
docker compose -f compose.yaml -f deploy/demo.yaml up -d
```

En XAMPP la plantilla deja la opción «Simulación» desactivada por defecto; puede habilitarse manualmente solo para pruebas locales. Selecciona un escenario desde el menú lateral; los datos y eventos están etiquetados, acotados y solo en memoria del navegador. No se ingieren automáticamente en MySQL ni se envían comandos al hardware. Al detener la simulación se descartan gráfica y avisos. Para deshabilitarla, cambia `DEMO_ENABLED` a `false` en `backend/config/xampp.local.php`. Para deshabilitar:

```sh
docker compose up -d
```

## Comprobaciones

```sh
npm test                       # estados, vigencia, colas, cambios de modo
npm run build                  # estáticos y gzip; límite 200 KiB
npm run package:embedded        # cabecera PROGMEM, sin firmware inventado
npm run test:integration        # stack separado sismoalert-test, HTTPS + MySQL reales
npm run test:browser            # Chromium del host; CA local confiable requerida
```

La suite de integración reinicializa **solo** la base del proyecto Docker `sismoalert-test`. No la apunte a una instalación operativa. La suite del navegador también crea cuentas de prueba de contraseña aleatoria en ese proyecto, sin publicarlas. Ejecute las suites de integración y navegador en secuencia, porque la primera reinicializa sus datos y prueba una caída de MySQL. Para detener únicamente las pruebas: `docker compose -p sismoalert-test -f compose.yaml -f deploy/test.yaml stop`.

Resultados y límites: [reporte de pruebas](docs/test-report.md). Los 30 minutos del ensayo unitario son tiempo sintético; no se presentan como una sesión física de 30 minutos.

## Estructura

- `web/`: archivos finales servibles por el receptor, sin PHP ni acceso a MySQL.
- `backend/`: API, migración, utilidades locales de administración y retención.
- `deploy/`: TLS, Compose de pruebas/demo y operación del equipo de apoyo.
- `tests/`: pruebas de dominio, HTTP/roles/MySQL y navegador.
- `tools/`: instalación, construcción y empaquetado.
- `firmware/`: requisitos de integración; los sketches V3 se mantienen en el proyecto de firmware del usuario.
- `docs/specification.md`: especificación original entregada por el usuario.

[Contrato API](docs/api-v1.md) · [Instalación y TLS](deploy/local-server.md) · [Copias y restauración](deploy/backup-restore.md) · [Plan de pruebas físicas](docs/test-plan.md)
