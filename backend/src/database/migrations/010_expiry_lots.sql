ALTER TABLE compra_items ADD COLUMN lote_codigo varchar(80), ADD COLUMN fecha_vencimiento date;
ALTER TABLE lotes ADD COLUMN saldo_inicial_estimado boolean NOT NULL DEFAULT false;
ALTER TABLE lotes ADD COLUMN cantidad_disponible numeric(12,3) NOT NULL DEFAULT 0 CHECK(cantidad_disponible>=0);

-- Historical lots did not track consumption. Allocate only the current stock,
-- newest receipts first (FIFO baseline); do not invent dates or stock movements.
WITH baseline AS (
 SELECT l.id,ci.cantidad,p.stock_actual,
 coalesce(sum(ci.cantidad) OVER(PARTITION BY ci.producto_id ORDER BY l.created_at DESC,l.id DESC ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),0) newer
 FROM lotes l JOIN compra_items ci ON ci.id=l.compra_item_id JOIN productos p ON p.id=ci.producto_id
)
UPDATE lotes l SET saldo_inicial_estimado=true,cantidad_disponible=greatest(0,least(b.cantidad,b.stock_actual-b.newer)) FROM baseline b WHERE b.id=l.id;

CREATE FUNCTION initialize_lot_quantity() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 SELECT cantidad INTO NEW.cantidad_disponible FROM compra_items WHERE id=NEW.compra_item_id;
 RETURN NEW;
END $$;
CREATE TRIGGER initialize_quantity BEFORE INSERT ON lotes FOR EACH ROW EXECUTE FUNCTION initialize_lot_quantity();
GRANT UPDATE(cantidad_disponible,codigo,fecha_vencimiento) ON lotes TO minimarket_runtime;
CREATE TRIGGER audit_lot_update AFTER UPDATE ON lotes FOR EACH ROW EXECUTE FUNCTION capture_business_audit();

CREATE TABLE lote_consumos(
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
 empresa_id uuid NOT NULL DEFAULT nullif(current_setting('app.empresa_id',true),'')::uuid,
 sucursal_id uuid NOT NULL DEFAULT nullif(current_setting('app.sucursal_id',true),'')::uuid,
 lote_id uuid NOT NULL REFERENCES lotes(id),movimiento_id uuid NOT NULL REFERENCES movimientos_inventario(id),
 cantidad numeric(12,3) NOT NULL, UNIQUE(lote_id,movimiento_id)
);
ALTER TABLE lote_consumos ENABLE ROW LEVEL SECURITY;
ALTER TABLE lote_consumos FORCE ROW LEVEL SECURITY;
CREATE POLICY scope ON lote_consumos TO minimarket_runtime
 USING(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid)
 WITH CHECK(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid);
GRANT SELECT,INSERT ON lote_consumos TO minimarket_runtime;
CREATE TRIGGER audit_lot_consumption AFTER INSERT ON lote_consumos FOR EACH ROW EXECUTE FUNCTION capture_business_audit();

CREATE FUNCTION consume_inventory_lots() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE item record; remaining numeric; used numeric;
BEGIN
 -- Product row is already locked by apply_stock; every writer locks it first.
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
  -- Restore the same lots when a sale is cancelled; do not invent expiry dates.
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
CREATE TRIGGER consume_lots AFTER INSERT ON movimientos_inventario FOR EACH ROW EXECUTE FUNCTION consume_inventory_lots();
