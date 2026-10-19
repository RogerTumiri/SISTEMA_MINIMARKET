# Normalización e integridad: análisis corregido

## Criterio utilizado

Un UUID no demuestra 2FN, 3FN ni BCNF. Hay que identificar **todas las claves candidatas y dependencias funcionales**, además de la semántica de los datos. El esquema también utiliza identificadores enteros y claves compuestas; no todas sus tablas tienen una PK UUID simple.

- **1FN:** atributos del dominio y ausencia de grupos repetidos usados como relaciones. La lista de métodos de pago en texto separado por comas se sustituyó por filas.
- **2FN:** los atributos no primos deben depender de cada clave candidata completa, no sólo de una parte. Una PK artificial no elimina dependencias parciales de otras claves candidatas.
- **3FN:** para cada dependencia no trivial X → A, X debe ser superclave o A atributo primo. Separar responsabilidades reduce dependencias transitivas; no basta con agregar un `id`.
- **BCNF:** exige que todo determinante no trivial sea superclave. No se declara cumplimiento general sin analizar reglas del negocio y excepciones.

## Cambios concretos

| Relación | Dependencia o problema | Solución |
|---|---|---|
| Empresa/sucursal | Sucursal → empresa; antes no había aislamiento organizativo. | Tablas `empresas` y `sucursales`; FK `(empresa_id,sucursal_id)` y políticas por ámbito. |
| Roles/permisos | Relación de varios permisos por rol. | `permisos` y `rol_permisos` con PK `(rol_id,permiso)`. La autorización de rutas conserva los roles existentes. |
| Métodos habilitados | Una celda guardaba varios valores. | `metodos_pago_habilitados` con PK `(empresa_id,sucursal_id,metodo)`. La API reconstruye el formato anterior sólo para compatibilidad del cliente. |
| Configuración | `clave` única global impedía configurar cada sucursal. | Unicidad `(empresa_id,sucursal_id,clave)`. |
| Productos | Código de barras único global e integridad insuficiente entre sucursales. | Unicidad del código dentro del ámbito y FK compuestas a sus catálogos. |
| Precios | Cambiar el producto perdía su precio anterior. | Tabla de eventos `producto_precios`; precio actual conservado en producto y cambios registrados por trigger. Historial protegido contra edición. |
| Compra/lote | La recepción necesitaba trazabilidad. | Cabecera `compras`, detalle `compra_items` y `lotes`. El lote referencia al ítem, sin repetir su producto. Un lote por ítem en esta implementación. |
| Venta/pago | Detalles y pagos son relaciones de varios elementos. | Se conservan cabecera, `venta_items` y `pagos`, con relaciones por ámbito y pago efectivo neto de vuelto. |
| Movimientos | Referencias polimórficas de texto no garantizaban existencia de la venta/compra. | `venta_id` y `compra_id` explícitos con FK; no pueden coexistir en una fila. Los campos antiguos se conservan para compatibilidad de la historia. |
| Variantes | Una variante podía apuntar a otro producto. | FK compuesta que incluye producto, variante y ámbito. |
| Stock | Varias rutas actualizaban saldo e historial por separado. | El movimiento bloquea el producto y actualiza el saldo en la misma transacción. No se permite editar directamente el stock. |
| Evidencia | Duplicar filas completas aumenta tamaño y puede copiar secretos. | Outbox y auditoría con referencias y metadatos escalares aprobados. No se usan JSON como sustituto del detalle comercial. |

## Excepciones deliberadas: no presentar como 3FN estricta de todo el esquema

1. Se repiten `empresa_id` y `sucursal_id` en tablas comerciales para RLS y FK compuestas. Como una sucursal determina su empresa, esa redundancia es una decisión de integridad y seguridad; está restringida por FK.
2. `productos.stock_actual` es una caché del libro de movimientos más el saldo inicial. Se protege con triggers y se compara mediante `inventario_conciliacion`. La fuente de cambios es el movimiento.
3. Totales, impuestos y subtotales almacenados son valores derivados conservados para documentos y reportes. Su existencia impide afirmar normalización estricta sin revisar las dependencias y reglas de cálculo.
4. Nombre, código y precio en `venta_items` describen lo vendido en ese momento. Son datos históricos del evento, no una copia que deba actualizarse cuando cambie el catálogo.
5. El precio actual del producto repite el último dato del historial para mantener las consultas y la API existentes. El trigger actualiza la historia de manera atómica.

Resultado: se mejoró la separación relacional con criterios de 3FN y se protegieron las redundancias necesarias. **No se afirma que todas las tablas satisfagan 3FN/BCNF estricta**, ni que normalización relacional sea una certificación ISO.

## Datos existentes y comprobación posterior

- Todos los registros antiguos se asignan inicialmente a una empresa y sucursal. Si representan varios negocios, se necesita una clasificación explícita de esos datos antes de habilitar el uso real de múltiples sucursales.
- La migración conserva diferencias históricas como `inventario_saldos_iniciales`. Es un saldo de apertura identificado, no movimientos antiguos inventados.
- Algunas restricciones son `NOT VALID`: exigen integridad en nuevas escrituras, pero no certifican automáticamente las filas heredadas. Deben corregirse los casos antiguos y ejecutar `ALTER TABLE ... VALIDATE CONSTRAINT ...` bajo control administrativo.
- La migración falla y revierte si encuentra contradicciones que impiden un índice único, por ejemplo varias cajas abiertas para el mismo usuario. No elige arbitrariamente qué documento borrar o cerrar.
- Los lotes registran recepción y vencimiento; no implementan todavía selección FEFO ni saldo individual por lote en cada venta. Esa ampliación exige reglas operativas adicionales.
- Las tablas históricas de tokens y auditoría anterior se conservan; los tokens anteriores se revocan y el nuevo flujo no las utiliza para autenticar ni como cadena firmada. No se atribuye integridad criptográfica retroactiva a evidencia antigua.

Consultas de revisión con la cuenta de migración:

```sql
SELECT conrelid::regclass AS tabla, conname
FROM pg_constraint
WHERE connamespace = 'public'::regnamespace AND NOT convalidated;

SELECT * FROM inventario_conciliacion WHERE diferencia <> 0;
SELECT * FROM inventario_saldos_iniciales WHERE cantidad <> 0;
```

Para consultar con la cuenta comercial, establezca el contexto de empresa/sucursal dentro de una transacción; sin contexto, RLS deniega las filas. Las pruebas desechables verificaron aislamiento, rechazo de FK entre sucursales, concurrencia de ventas, recepción única y conciliación del stock.
