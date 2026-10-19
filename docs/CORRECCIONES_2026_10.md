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
