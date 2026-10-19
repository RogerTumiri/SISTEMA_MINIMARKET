# Correcciones y verificación

## A1. Ventas del vendedor

Causa reproducida: GET /ventas exigía ADMINISTRADOR y devolvía 403 al vendedor. La pantalla ocultaba el fallo. Flutter tampoco tenía suscripción Socket.IO.

Cambios: permiso de lectura a VENDEDOR con filtro obligatorio por su id (ignora intentos de consultar otro vendedor); aviso de error y reintento; suscripción por sesión a ventas y cajas, reconexión y actualización de proveedores de datos. La anulación sigue restringida al administrador y emite evento tras finalizar la transacción.

Archivos: ventas.routes.ts, ventas.controller.ts, business_events.dart, main_layout.dart, sales_screen.dart; pruebas seller-sales.test.ts y sales_refresh_test.dart.

Resultado: backend 21/21; Flutter 61/61; compilación TypeScript correcta. La prueba nueva fallaba antes con 403 y ahora pasa.

Hipótesis descartadas en el código: listar no exige caja abierta ni estado; usa fecha explícita UTC enviada por Flutter, orden descendente y paginación; no usa caché Redis. El ámbito empresa/sucursal se aplica por transacción y RLS. El evento venta.nueva ya se emitía; faltaba el receptor Flutter. La revisión local ya existía, pero no solucionaba el 403.

Verificación manual pendiente sobre la nueva compilación: entrar como vendedor, abrir caja, vender en efectivo y QR, abrir Ventas; comprobar recibo y cierre; con un administrador de la misma sucursal abierto, verificar actualización del dashboard. Cerrar y volver a abrir la aplicación: la venta debe continuar visible. Solicitar vendedor_id ajeno no debe devolver ventas ajenas. El vendedor no puede anular; solicitar esa acción al administrador.

## Estado inicial

Antes de los cambios: backend 20/20 y Flutter 60/60. Las pruebas HTTP necesitan permisos de conexión local; el entorno restringido devuelve EACCES. Respaldo Git local a7cfb5f, autorizado por el usuario. No se incluyeron archivos .env.

## A2. Duplicados detectados

Diagnóstico de solo lectura: cuatro productos, un grupo de nombres duplicados, ningún código duplicado por empresa. Coca Cola: código 777, stock 100, cero ventas; código 123456, stock 126, seis ventas. El usuario confirmó que son el mismo producto y pidió preparar la fusión. No se han borrado ni fusionado registros ni aplicado el índice único.

## A3. Renovación de sesión


Causa reproducida: auth_sessions vencía en 15 minutos, igual que el JWT. Una renovación a los 16 minutos se rechazaba. El interceptor también borraba los tokens ante errores de red y excluía /auth/me de la renovación.

Cambios: acceso de 15 minutos, sesión renovable de 7 días por defecto (SESSION_IDLE_SECONDS configurable de 30 minutos a 30 días), rotación del token de renovación y extensión de la vigencia. Cliente con renovación preventiva, petición única compartida entre solicitudes simultáneas, reintento de peticiones y protección contra respuestas 401 tardías. Un fallo de red/503 conserva los tokens. Un rechazo de renovación muestra «Su sesión expiró, inicie sesión nuevamente». El carrito se conserva para la misma cuenta tras expirar y se descarta al salir explícitamente o cambiar de cuenta. Se registran motivos sin tokens ni contraseñas.

Archivos: auth.service.ts, session_interceptor.dart, dio_client.dart, auth_provider.dart, pos_screen.dart y .env.example. Pruebas nuevas: session-renewal.test.ts, session_renewal_test.dart y ampliación de navigation_state_test.dart.

Resultados: backend 22/22; Flutter 66/66; TypeScript compila. Incluye expiración, tres 401 simultáneos, renovación preventiva, 503, rechazo definitivo y carrito tras reingreso.

Verificación manual: iniciar una sesión nueva (las anteriores conservan su vencimiento previo), trabajar más de 16 minutos; interrumpir temporalmente la conexión y restaurarla; verificar que un corte no borre la sesión. Revocar la cuenta desde Administración: debe solicitar nuevo acceso. La memoria del carrito se conserva durante esa reautenticación, no después de cerrar completamente el navegador.

## A2. Prevención de nuevos duplicados

Causa: solo había unicidad de código por sucursal; el nombre no se validaba ni en formulario ni en SQL.

Cambios: comprobación con espera de 400 ms y descarte de respuestas antiguas; aviso con nombre/código y enlace al producto, reactivación para inactivos; guardado deshabilitado durante comprobación, duplicado o error. Backend responde 409 y PostgreSQL normaliza tildes, mayúsculas y espacios. Trigger con bloqueo transaccional impide nuevos duplicados por empresa; índice único de códigos por empresa. La migración 011 y su reversión están versionadas. El índice único de nombres está preparado en pending-migrations/012_product_name_unique.sql y NO aplicado porque existen duplicados históricos.

Archivos: productos.service.ts, productos.controller.ts, productos.routes.ts, errorHandler.middleware.ts, product_form_screen.dart; migración 011, reversión 011 e índice pendiente 012. Scripts product-preflight.cjs y backup-before-changes.cjs. Pruebas product_duplicate_test.dart y ampliación de check-commerce.ts.

Resultados: backend 22/22; Flutter 67/67. Integración PostgreSQL aprobada: nombre acentuado, espacios, inactivos, 409, rechazo SQL directo y nombres iguales permitidos entre empresas distintas; ventas nocturnas, vuelto, compras, lotes y kardex continúan funcionando. Respaldo comercial 236286 bytes y auditoría 86930 bytes, legibles por pg_restore --list. Migración 011 aplicada sin fusionar ni borrar datos.

Verificación manual: escribir «  COCA   CÓLA » en Nuevo producto; comprobar aviso y botón Crear deshabilitado. Editar un producto sin cambiar su nombre; comprobar que puede guardarse. Intentar POST directo duplicado: 409. Revisar propuesta de fusión antes de habilitar el índice final.

### Resolución posterior autorizada

El usuario canceló la fusión y pidió borrar el producto más reciente. Se verificaron fechas: 123456 se creó el 18/10/2026 a las 02:15 UTC; 777 a las 23:00 UTC. Después de un nuevo respaldo se retiró 777 mediante baja lógica (activo=false, deleted_at), conservando compras, lotes y movimientos para trazabilidad. Se mantuvo 123456 con stock 126, precio 20 y costo 18,95. No se sumaron existencias ni se modificaron precios.

El índice único productos_nombre_empresa quedó APLICADO con la migración 012 sobre registros no retirados; incluye productos inactivos, que reservan su nombre. El trigger y la consulta también detectan los retirados para proponer reactivación. La propuesta de fusión quedó cancelada. Reversión SQL disponible; las migraciones nunca borran filas. Integración comercial, backend 22/22 y Flutter 67/67 aprobados nuevamente.

## B1. Acciones e instalación

Causa: Instalar app se mostraba siempre en la cabecera web, sin atender al estado de instalación; la llamada a venta estaba duplicada en un contenedor del dashboard.

Cambios: instalación al pie izquierdo del menú (o junto al área inferior en móvil), botón Nueva venta en cabecera, eliminación del contenedor de la próxima venta. Visibilidad sincronizada con beforeinstallprompt/appinstalled; oculta en navegadores no compatibles o aplicación instalada. En iOS abre las instrucciones de Safari.

Archivos: main_layout.dart, dashboard_screen.dart, install_app_button.dart, plataformas app_install_web/stub.dart, web/install.js; pruebas install.test.cjs y navigation_test.dart. Capturas del dashboard actualizadas y revisadas.

Resultados: 6/6 pruebas de instalación web; 71/71 Flutter, incluidos 360/768/1024/1440 px; backend 22/22. Verificación manual: en Chrome/Edge con instalación habilitada pulsar el botón inferior y aceptar el diálogo nativo; tras instalar debe desaparecer. En Safari iOS revisar la indicación Compartir → Agregar a inicio. Nueva venta debe abrir POS en cada tamaño.

## B2 — Tema fluido
Causa: transición global y botón de 280 ms; preferencia inicial fija en claro. Se usan 160 ms y la preferencia del sistema en la primera visita. Medición con reloj de animación: 288 ms antes, 160 ms después (no representa FPS de hardware). Calendario: se fijó la fecha de referencia de las pruebas visuales para evitar diferencias al cambiar de día.
Pruebas: 22/22 backend, 72/72 Flutter. Verificación manual: alternar claro/oscuro y recargar; primera visita sin preferencia sigue al sistema.


## B3 y B4 — Fotos locales y catálogo adaptable

Causa: la entidad ya tenía imagen_url, pero faltaban carga, validación, compresión, selector y presentación. El catálogo usaba filas sin fotos y no permitía avanzar a los productos de otras páginas.

Cambios: cámara/galería y vista previa; compresión cliente hasta 800 px y 150 KB; validación de contenido real JPG/PNG/WebP en servidor, límite de 5 MB/40 MP, eliminación de metadatos y WebP hasta 150 KB, miniatura de 300 px. Se guardan en backend/uploads/img/productos/<empresa>/ con nombres aleatorios. Sustituir o quitar foto elimina el archivo anterior después de confirmar la operación. No se guardan originales. Mantener esta carpeta al desplegar y respaldarla junto con la base. Las fotos son recursos estáticos públicos; no incluyen datos de autenticación.

Tarjetas con sombras discretas, dos columnas en celular y hasta seis según el ancho disponible, nombres largos acotados, precio y estado de stock. Fotos visibles en catálogo, búsqueda del POS, carrito y movimientos. Acciones de administración protegidas en cliente y servidor. Paginación funcional. El formulario conserva el ID si la ficha se creó pero la foto falló, para permitir reintentar sin crear otro producto. Se clonó el multipart al reintentar tras renovar sesión.

Pruebas: 25/25 backend; 82/82 Flutter; 6/6 instalación; 3/3 servidor web. Integración real con base desechable: venta visible para vendedor, permisos, carga y eliminación de foto, duplicados, cobros, vuelto, inventario, compras, lotes, anulación, Excel y PDF. Capturas verificadas en 360/768/1024/1440 y orientación invertida, claro y oscuro. Las tres imágenes medidas son fixtures sintéticos; no se recibieron tres fotos reales. No se midieron FPS en teléfono físico. El SDK Android no está instalado en la ruta configurada: no se generó un APK nuevo.

### Corrección adicional del servidor local
La revisión final detectó que serve-web.js sólo reenviaba REST y archivos, no el upgrade WebSocket. Se añadió proxy fijo de Socket.IO para HTTP/HTTPS con comprobación de origen; se mantuvo la validación del token en backend. Prueba real con Socket.IO demuestra recepción de venta.nueva a través del proxy. Se conservan cabeceras de caché inmutable de fotos; los datos API siguen sin caché.

### Pasos de comprobación manual
1. Entrar como vendedor, abrir caja, registrar una venta y consultar Ventas. Abrir otra sesión de la misma sucursal para comprobar la actualización.
2. Como administrador, crear/editar un producto, elegir foto, guardar y comprobar la miniatura. Cambiar y quitar la foto; volver a abrir la ficha.
3. Intentar crear el mismo nombre cambiando mayúsculas, espacios o tildes: debe mostrarse el existente y bloquear Guardar.
4. Probar 360, 768, 1024 y 1440 px, girar el teléfono y alternar tema. El botón Nueva venta debe abrir POS; Instalar app sólo aparece cuando el navegador permite ofrecer la instalación o instrucciones de iOS.
5. Mantener la sesión más de 15 minutos y seguir operando; probar una desconexión breve. La sesión no debe cerrarse por un fallo de red.

La comprobación manual con una sesión real del usuario y cámara física queda pendiente; las pruebas anteriores usaron identidad y datos aislados.
