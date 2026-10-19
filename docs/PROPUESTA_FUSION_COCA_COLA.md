# Fusión preparada para revisión

Estado: propuesta CANCELADA por instrucción posterior del usuario. Se autorizó retirar el registro creado más recientemente (777) y conservar el anterior (123456), sin fusionar existencias ni precios. Este documento conserva la propuesta descartada como referencia del diagnóstico.

| Registro | Código | Stock | Costo | Precio | Ventas |
|---|---|---:|---:|---:|---:|
| cfbe830f-557b-4232-8099-881bb43a23c3 | 777 | 100 | 10,00 | 21,00 | 0 |
| d0e264a9-b8ec-432b-94ee-af7753d31b4f | 123456 | 126 | 18,95 | 20,00 | 6 |

## Resultado propuesto

Conservar como principal el registro 123456: stock conjunto 226, precio de venta 20,00 y costo promedio ponderado 14,99. Conservar el código 777 como alias de búsqueda, no perder la posibilidad de escanearlo.

El producto 777 tiene una compra de 100 unidades y el lote 25 con vencimiento 31/10/2026. El principal tiene una compra de 60 unidades y lote LOTE-05cdbf88 con vencimiento 20/10/2026, además de un ajuste inicial y seis ventas. No basta con sumar stock ni cambiar ids: los lotes están vinculados al producto a través del detalle de compra y los movimientos son inmutables.

## Procedimiento necesario

1. Respaldo PostgreSQL y ensayo en una copia desechable.
2. Registrar una transferencia identificada de 100 unidades mediante movimientos compensatorios, conservando todas las compras y ventas originales.
3. Incorporar una referencia explícita del producto actual en los lotes, manteniendo su detalle de compra de origen, y adaptar el consumo por vencimiento. Trasladar el lote 25 sin modificar su fecha ni inventar una compra nueva.
4. Conservar el registro anterior, desactivado y con nombre archivado inequívoco. Guardar relación de fusión y código alternativo. No borrar registros.
5. Verificar stock 226, kardex conciliado, ambas fechas de vencimiento, seis ventas intactas y escaneo de ambos códigos.
6. Aplicar el índice único por empresa y nombre normalizado una vez que el reporte de duplicados esté vacío.

La fusión modifica valoración, precio del registro 777 y asignación de lotes. Requiere aprobar este resultado antes de ejecutar la transferencia. Mientras tanto, la validación puede impedir nuevos duplicados sin modificar los existentes.
