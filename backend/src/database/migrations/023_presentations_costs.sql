-- Tamaños como productos independientes, presentaciones (paquete/caja), costo
-- promedio ponderado, cobro sin duplicados y anulación trazable de compras.
-- Aditiva: no borra ni reescribe ventas, compras ni movimientos existentes.

-- ── 1. Productos: tamaño/presentación comercial y costos calculados ─────────
-- "presentacion" queda NULL en los registros históricos: no se les atribuye tamaño.
ALTER TABLE productos
  ADD COLUMN presentacion varchar(60),
  ADD COLUMN costo_promedio numeric(14,4),
  ADD COLUMN ultimo_costo numeric(14,4),
  ADD CONSTRAINT productos_costos_no_negativos CHECK (coalesce(costo_promedio,0) >= 0 AND coalesce(ultimo_costo,0) >= 0),
  ADD CONSTRAINT productos_presentacion_no_vacia CHECK (presentacion IS NULL OR btrim(presentacion) <> '');
COMMENT ON COLUMN productos.presentacion IS 'Tamaño o contenido comercial (2 L, 500 ml). Cada tamaño es un producto distinto.';
COMMENT ON COLUMN productos.costo_promedio IS 'Costo promedio ponderado por unidad base; lo actualiza cada recepción de compra.';
COMMENT ON COLUMN productos.ultimo_costo IS 'Costo por unidad base de la última recepción.';

-- El nombre deja de ser único por sí solo: lo es junto con el tamaño.
DROP INDEX productos_nombre_empresa;
CREATE UNIQUE INDEX productos_nombre_empresa ON productos
  (empresa_id, sucursal_id, normalize_product_name(nombre), normalize_product_name(coalesce(presentacion,'')))
  WHERE deleted_at IS NULL;

CREATE FUNCTION find_product_size_duplicate(product_name text, product_size text, excluded_id uuid)
RETURNS TABLE(id uuid, nombre varchar, presentacion varchar, codigo_barras varchar, activo boolean, deleted_at timestamptz, sucursal_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
 SELECT p.id,p.nombre,p.presentacion,p.codigo_barras,p.activo,p.deleted_at,p.sucursal_id FROM productos p
 WHERE p.empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid
 AND p.sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid
 AND normalize_product_name(p.nombre)=normalize_product_name(product_name)
 AND normalize_product_name(coalesce(p.presentacion,''))=normalize_product_name(coalesce(product_size,''))
 AND (excluded_id IS NULL OR p.id<>excluded_id)
 ORDER BY p.activo DESC,p.created_at LIMIT 1;
$$;
REVOKE ALL ON FUNCTION find_product_size_duplicate(text,text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION find_product_size_duplicate(text,text,uuid) TO minimarket_runtime;

CREATE OR REPLACE FUNCTION protect_product_name() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.empresa_id=OLD.empresa_id AND NEW.sucursal_id=OLD.sucursal_id
 AND normalize_product_name(NEW.nombre)=normalize_product_name(OLD.nombre)
 AND normalize_product_name(coalesce(NEW.presentacion,''))=normalize_product_name(coalesce(OLD.presentacion,'')) THEN RETURN NEW; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(NEW.empresa_id::text||NEW.sucursal_id::text||normalize_product_name(NEW.nombre),0));
 IF EXISTS(SELECT 1 FROM productos p WHERE p.empresa_id=NEW.empresa_id AND p.sucursal_id=NEW.sucursal_id
   AND normalize_product_name(p.nombre)=normalize_product_name(NEW.nombre)
   AND normalize_product_name(coalesce(p.presentacion,''))=normalize_product_name(coalesce(NEW.presentacion,''))
   AND p.id<>NEW.id) THEN
   RAISE EXCEPTION 'Este producto ya existe con ese tamaño' USING ERRCODE='23505',CONSTRAINT='productos_nombre_empresa';
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER productos_nombre_unico ON productos;
CREATE TRIGGER productos_nombre_unico BEFORE INSERT OR UPDATE OF nombre, presentacion, empresa_id, sucursal_id ON productos
FOR EACH ROW EXECUTE FUNCTION protect_product_name();

-- ── 2. Presentaciones de venta (paquete, caja) con equivalencia en unidades base ──
CREATE TABLE producto_presentaciones(
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
 empresa_id uuid NOT NULL DEFAULT nullif(current_setting('app.empresa_id',true),'')::uuid,
 sucursal_id uuid NOT NULL DEFAULT nullif(current_setting('app.sucursal_id',true),'')::uuid,
 producto_id uuid NOT NULL,
 nombre varchar(60) NOT NULL CHECK (btrim(nombre) <> ''),
 unidades numeric(12,3) NOT NULL CHECK (unidades > 0),
 codigo_barras varchar(50),
 precio_venta numeric(12,2) NOT NULL CHECK (precio_venta >= 0),
 activo boolean NOT NULL DEFAULT true,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(empresa_id,sucursal_id,id),
 FOREIGN KEY(empresa_id,sucursal_id,producto_id) REFERENCES productos(empresa_id,sucursal_id,id)
);
CREATE UNIQUE INDEX producto_presentaciones_nombre ON producto_presentaciones(producto_id, lower(btrim(nombre))) WHERE activo;
CREATE UNIQUE INDEX producto_presentaciones_codigo ON producto_presentaciones(empresa_id,sucursal_id,codigo_barras) WHERE codigo_barras IS NOT NULL AND activo;
CREATE INDEX producto_presentaciones_producto ON producto_presentaciones(producto_id);
ALTER TABLE producto_presentaciones ENABLE ROW LEVEL SECURITY;
ALTER TABLE producto_presentaciones FORCE ROW LEVEL SECURITY;
CREATE POLICY scope ON producto_presentaciones TO minimarket_runtime
 USING(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid)
 WITH CHECK(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid);
GRANT SELECT,INSERT,UPDATE ON producto_presentaciones TO minimarket_runtime;
CREATE TRIGGER business_audit AFTER INSERT OR UPDATE ON producto_presentaciones FOR EACH ROW EXECUTE FUNCTION capture_business_audit();

-- ── 3. Compras: presentación comprada y costo exacto por unidad base ────────
-- cantidad sigue siendo unidades base; subtotal = presentaciones × costo por presentación.
ALTER TABLE compra_items
  ADD COLUMN presentacion_nombre varchar(60),
  ADD COLUMN presentacion_cantidad numeric(12,3),
  ADD COLUMN unidades_por_presentacion numeric(12,3),
  ADD COLUMN costo_presentacion numeric(12,2),
  ADD COLUMN costo_unitario numeric(14,4),
  ADD CONSTRAINT compra_items_presentacion CHECK (
    (presentacion_cantidad IS NULL AND unidades_por_presentacion IS NULL AND costo_presentacion IS NULL)
    OR (presentacion_cantidad > 0 AND unidades_por_presentacion > 0 AND costo_presentacion >= 0
        AND cantidad = presentacion_cantidad * unidades_por_presentacion)),
  ADD CONSTRAINT compra_items_costo_unitario CHECK (costo_unitario IS NULL OR costo_unitario >= 0);
ALTER TABLE compras ADD COLUMN anulada_por uuid, ADD COLUMN anulada_en timestamptz;

-- ── 4. Ventas: presentación vendida, costo aplicado y clave contra cobros duplicados ──
ALTER TABLE venta_items
  ADD COLUMN presentacion_id uuid,
  ADD COLUMN presentacion_nombre varchar(60),
  ADD COLUMN presentacion_cantidad numeric(12,3),
  ADD COLUMN unidades_por_presentacion numeric(12,3),
  ADD COLUMN precio_presentacion numeric(12,2),
  ADD COLUMN costo_unitario numeric(14,4),
  ADD CONSTRAINT venta_items_presentacion CHECK (
    (presentacion_cantidad IS NULL AND unidades_por_presentacion IS NULL AND precio_presentacion IS NULL)
    OR (presentacion_cantidad > 0 AND unidades_por_presentacion > 0 AND precio_presentacion >= 0
        AND cantidad = presentacion_cantidad * unidades_por_presentacion)),
  ADD CONSTRAINT venta_items_costo_unitario CHECK (costo_unitario IS NULL OR costo_unitario >= 0);
COMMENT ON COLUMN venta_items.costo_unitario IS 'Costo promedio por unidad base aplicado al vender. NULL: el producto no tenía costo registrado.';
ALTER TABLE ventas ADD COLUMN clave_idempotencia uuid;
CREATE UNIQUE INDEX ventas_clave_idempotencia ON ventas(empresa_id,sucursal_id,clave_idempotencia) WHERE clave_idempotencia IS NOT NULL;

-- ── 5. Lotes: la anulación de una compra retira exactamente sus propios lotes ──
CREATE OR REPLACE FUNCTION consume_inventory_lots() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE item record; remaining numeric; used numeric;
BEGIN
 IF NEW.venta_id IS NOT NULL AND EXISTS(
   SELECT 1 FROM ventas WHERE id=NEW.venta_id AND es_simulada
 ) THEN RETURN NEW; END IF;
 IF NEW.cantidad_cambio<0 AND NEW.compra_id IS NOT NULL THEN
  remaining=-NEW.cantidad_cambio;
  FOR item IN SELECT l.id,l.cantidad_disponible FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id
   WHERE ci.compra_id=NEW.compra_id AND ci.producto_id=NEW.producto_id AND l.cantidad_disponible>0
   ORDER BY l.created_at,l.id FOR UPDATE OF l LOOP
   EXIT WHEN remaining<=0;
   used=least(remaining,item.cantidad_disponible);
   UPDATE lotes SET cantidad_disponible=cantidad_disponible-used WHERE id=item.id;
   INSERT INTO lote_consumos(lote_id,movimiento_id,cantidad) VALUES(item.id,NEW.id,used);
   remaining=remaining-used;
  END LOOP;
  IF remaining>0 THEN
   RAISE EXCEPTION 'La compra ya tiene unidades vendidas o ajustadas y no puede anularse' USING ERRCODE='P0001';
  END IF;
  RETURN NEW;
 END IF;
 IF NEW.cantidad_cambio<0 THEN
  remaining=-NEW.cantidad_cambio;
  FOR item IN SELECT l.id,l.cantidad_disponible FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id
   WHERE ci.producto_id=NEW.producto_id AND l.cantidad_disponible>0
   ORDER BY l.fecha_vencimiento ASC NULLS LAST,l.created_at,l.id FOR UPDATE OF l LOOP
   EXIT WHEN remaining<=0;
   used=least(remaining,item.cantidad_disponible);
   UPDATE lotes SET cantidad_disponible=cantidad_disponible-used WHERE id=item.id;
   INSERT INTO lote_consumos(lote_id,movimiento_id,cantidad) VALUES(item.id,NEW.id,used);
   remaining=remaining-used;
  END LOOP;
 ELSIF NEW.tipo_movimiento='DEVOLUCION' AND NEW.venta_id IS NOT NULL THEN
  remaining=NEW.cantidad_cambio;
  FOR item IN SELECT c.lote_id,sum(c.cantidad) quantity FROM lote_consumos c
   JOIN movimientos_inventario m ON m.id=c.movimiento_id
   WHERE m.venta_id=NEW.venta_id AND m.producto_id=NEW.producto_id
   GROUP BY c.lote_id HAVING sum(c.cantidad)>0 ORDER BY c.lote_id LOOP
   EXIT WHEN remaining<=0;
   used=least(remaining,item.quantity);
   UPDATE lotes SET cantidad_disponible=cantidad_disponible+used WHERE id=item.lote_id;
   INSERT INTO lote_consumos(lote_id,movimiento_id,cantidad) VALUES(item.lote_id,NEW.id,-used);
   remaining=remaining-used;
  END LOOP;
 END IF;
 RETURN NEW;
END $$;

-- ── 6. Costo promedio inicial: solo con datos ya registrados ────────────────
-- Parte del costo cargado al crear la ficha (si lo había) y aplica el promedio
-- ponderado en cada recepción de compra, en orden. No se inventa ningún costo:
-- un producto sin costo ni compras queda con costo_promedio NULL.
DO $$
DECLARE p record; m record; avg_cost numeric; last_cost numeric;
BEGIN
 FOR p IN SELECT id, precio_compra FROM productos LOOP
  SELECT nullif(precio_compra,0) INTO avg_cost FROM producto_precios WHERE producto_id=p.id ORDER BY vigente_desde, id LIMIT 1;
  last_cost := nullif(p.precio_compra,0);
  FOR m IN SELECT stock_anterior, cantidad_cambio, precio_costo FROM movimientos_inventario
    WHERE producto_id=p.id AND tipo_movimiento='COMPRA' AND precio_costo IS NOT NULL AND cantidad_cambio>0
    ORDER BY created_at, id LOOP
   IF avg_cost IS NULL OR m.stock_anterior<=0 THEN avg_cost := m.precio_costo;
   ELSE avg_cost := (m.stock_anterior*avg_cost + m.cantidad_cambio*m.precio_costo)/(m.stock_anterior+m.cantidad_cambio);
   END IF;
   last_cost := m.precio_costo;
  END LOOP;
  IF avg_cost IS NOT NULL OR last_cost IS NOT NULL THEN
   UPDATE productos SET costo_promedio=round(coalesce(avg_cost,last_cost),4), ultimo_costo=coalesce(last_cost,round(avg_cost,4)) WHERE id=p.id;
  END IF;
 END LOOP;
END $$;

-- Reversión (los datos existentes no cambian; se pierden solo los campos nuevos):
-- DROP TRIGGER productos_nombre_unico ON productos;
-- CREATE TRIGGER productos_nombre_unico BEFORE INSERT OR UPDATE OF nombre, empresa_id, sucursal_id ON productos FOR EACH ROW EXECUTE FUNCTION protect_product_name();
--   (restaurar protect_product_name y consume_inventory_lots desde 011/020)
-- DROP INDEX productos_nombre_empresa;
-- CREATE UNIQUE INDEX productos_nombre_empresa ON productos(empresa_id,sucursal_id,normalize_product_name(nombre)) WHERE deleted_at IS NULL;
--   (solo si no hay dos productos con el mismo nombre y distinto tamaño)
-- DROP FUNCTION find_product_size_duplicate(text,text,uuid);
-- DROP TABLE producto_presentaciones;
-- DROP INDEX ventas_clave_idempotencia;
-- ALTER TABLE ventas DROP COLUMN clave_idempotencia;
-- ALTER TABLE venta_items DROP COLUMN presentacion_id, DROP COLUMN presentacion_nombre, DROP COLUMN presentacion_cantidad,
--   DROP COLUMN unidades_por_presentacion, DROP COLUMN precio_presentacion, DROP COLUMN costo_unitario;
-- ALTER TABLE compras DROP COLUMN anulada_por, DROP COLUMN anulada_en;
-- ALTER TABLE compra_items DROP COLUMN presentacion_nombre, DROP COLUMN presentacion_cantidad,
--   DROP COLUMN unidades_por_presentacion, DROP COLUMN costo_presentacion, DROP COLUMN costo_unitario;
-- ALTER TABLE productos DROP COLUMN presentacion, DROP COLUMN costo_promedio, DROP COLUMN ultimo_costo;

-- ── 7. Corrección de 022 ─────────────────────────────────────────────────────
-- Anular una venta devuelve unidades a su lote con un consumo NEGATIVO
-- (consume_inventory_lots). La restricción "cantidad > 0" de 022 lo impedía.
ALTER TABLE lote_consumos DROP CONSTRAINT IF EXISTS lote_consumos_cantidad_positiva;
ALTER TABLE lote_consumos ADD CONSTRAINT lote_consumos_cantidad_no_cero CHECK (cantidad <> 0);
-- Reversión: ALTER TABLE lote_consumos DROP CONSTRAINT lote_consumos_cantidad_no_cero;
