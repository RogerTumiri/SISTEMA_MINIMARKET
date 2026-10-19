-- Preserve pre-migration differences as an explicit baseline, not fabricated events.
CREATE TABLE inventario_saldos_iniciales(
 producto_id uuid PRIMARY KEY REFERENCES productos(id),empresa_id uuid NOT NULL,sucursal_id uuid NOT NULL,
 cantidad numeric(12,3) NOT NULL,registrado_en timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(empresa_id,sucursal_id,producto_id) REFERENCES productos(empresa_id,sucursal_id,id));
INSERT INTO inventario_saldos_iniciales SELECT p.id,p.empresa_id,p.sucursal_id,p.stock_actual-coalesce(sum(m.cantidad_cambio),0),now() FROM productos p LEFT JOIN movimientos_inventario m ON m.producto_id=p.id GROUP BY p.id;
ALTER TABLE inventario_saldos_iniciales ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventario_saldos_iniciales FORCE ROW LEVEL SECURITY;
CREATE POLICY scope ON inventario_saldos_iniciales TO minimarket_runtime USING(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid);
GRANT SELECT ON inventario_saldos_iniciales TO minimarket_runtime;
CREATE FUNCTION apply_stock_movement() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE current_stock numeric; BEGIN
 SELECT stock_actual INTO current_stock FROM productos WHERE id=NEW.producto_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Producto no disponible en la sucursal'; END IF;
 IF current_stock+NEW.cantidad_cambio<0 THEN RAISE EXCEPTION 'Stock insuficiente'; END IF;
 NEW.stock_anterior=current_stock; NEW.stock_resultante=current_stock+NEW.cantidad_cambio;
 UPDATE productos SET stock_actual=NEW.stock_resultante WHERE id=NEW.producto_id;
 RETURN NEW;
END $$;
CREATE TRIGGER apply_stock BEFORE INSERT ON movimientos_inventario FOR EACH ROW EXECUTE FUNCTION apply_stock_movement();
CREATE FUNCTION protect_stock_cache() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.stock_actual<>0 THEN RAISE EXCEPTION 'El stock inicial debe registrarse como movimiento'; END IF;
 ELSIF NEW.stock_actual IS DISTINCT FROM OLD.stock_actual AND pg_trigger_depth()<2 THEN
  RAISE EXCEPTION 'El stock sólo puede cambiar mediante movimientos de inventario';
 END IF; RETURN NEW;
END $$;
CREATE TRIGGER protect_stock BEFORE INSERT OR UPDATE OF stock_actual ON productos FOR EACH ROW EXECUTE FUNCTION protect_stock_cache();
CREATE FUNCTION immutable_movement() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'Los movimientos se corrigen mediante un movimiento compensatorio'; END $$;
CREATE TRIGGER immutable_movement BEFORE UPDATE OR DELETE ON movimientos_inventario FOR EACH ROW EXECUTE FUNCTION immutable_movement();
DROP VIEW inventario_conciliacion;
CREATE VIEW inventario_conciliacion WITH(security_invoker=true) AS
 SELECT p.id,p.empresa_id,p.sucursal_id,p.stock_actual,coalesce(b.cantidad,0)+coalesce(sum(m.cantidad_cambio),0) AS stock_movimientos,
 p.stock_actual-coalesce(b.cantidad,0)-coalesce(sum(m.cantidad_cambio),0) AS diferencia
 FROM productos p LEFT JOIN inventario_saldos_iniciales b ON b.producto_id=p.id
 LEFT JOIN movimientos_inventario m ON m.producto_id=p.id GROUP BY p.id,b.cantidad;
GRANT SELECT ON inventario_conciliacion TO minimarket_runtime;
