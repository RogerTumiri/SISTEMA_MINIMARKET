-- A unique index enforces the global auditor invariant even under RLS.
DO $$ DECLARE auditor integer; BEGIN
 SELECT id INTO auditor FROM roles WHERE nombre='AUDITOR_GENERAL';
 EXECUTE format('CREATE UNIQUE INDEX una_cuenta_auditor_general ON usuarios(rol_id) WHERE rol_id=%s',auditor);
END $$;
REVOKE UPDATE,DELETE ON producto_precios FROM minimarket_runtime;
CREATE FUNCTION proteger_historial_precio() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP <> 'INSERT' OR pg_trigger_depth()<2 THEN
  RAISE EXCEPTION 'El historial de precios sólo se registra mediante cambios del producto';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER historial_precio_inmutable BEFORE INSERT OR UPDATE OR DELETE ON producto_precios
FOR EACH ROW EXECUTE FUNCTION proteger_historial_precio();
ALTER TABLE movimientos_inventario ADD CONSTRAINT una_referencia_comercial
CHECK(num_nonnulls(venta_id,compra_id)<=1) NOT VALID;
