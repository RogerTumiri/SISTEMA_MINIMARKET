-- Explicit origin for an authorized demonstration; existing sales remain real.
ALTER TABLE ventas ADD COLUMN es_simulada boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ventas.es_simulada IS 'Historial sintético para demostración; no representa cobros reales.';

-- The demo importer balances its own stock entries and exits. It must never
-- consume actual expiry lots, nor put artificial units back into those lots.
CREATE OR REPLACE FUNCTION consume_inventory_lots() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE item record; remaining numeric; used numeric;
BEGIN
 IF NEW.venta_id IS NOT NULL AND EXISTS(
   SELECT 1 FROM ventas WHERE id=NEW.venta_id AND es_simulada
 ) THEN RETURN NEW; END IF;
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
