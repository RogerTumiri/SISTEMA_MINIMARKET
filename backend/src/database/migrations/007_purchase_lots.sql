ALTER TABLE compras DROP CONSTRAINT compras_estado_check;
ALTER TABLE compras ADD CONSTRAINT compras_estado_check CHECK(estado IN('BORRADOR','APROBADA','CONFIRMADA','ANULADA'));
CREATE TABLE lotes(
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
 empresa_id uuid NOT NULL DEFAULT nullif(current_setting('app.empresa_id',true),'')::uuid,
 sucursal_id uuid NOT NULL DEFAULT nullif(current_setting('app.sucursal_id',true),'')::uuid,
 compra_item_id uuid NOT NULL UNIQUE,codigo varchar(80) NOT NULL,fecha_vencimiento date,
 created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(empresa_id,sucursal_id,compra_item_id) REFERENCES compra_items(empresa_id,sucursal_id,id));
ALTER TABLE lotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE lotes FORCE ROW LEVEL SECURITY;
CREATE POLICY scope ON lotes TO minimarket_runtime USING(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid) WITH CHECK(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid AND sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid);
GRANT SELECT,INSERT ON lotes TO minimarket_runtime;
CREATE TRIGGER business_audit AFTER INSERT ON lotes FOR EACH ROW EXECUTE FUNCTION capture_business_audit();
-- Deferred parent references permit writing stock movements before the document header.
DO $$ DECLARE fk record; BEGIN
 FOR fk IN SELECT conname FROM pg_constraint WHERE conrelid='movimientos_inventario'::regclass AND contype='f' AND confrelid IN('ventas'::regclass,'compras'::regclass)
 LOOP EXECUTE format('ALTER TABLE movimientos_inventario ALTER CONSTRAINT %I DEFERRABLE INITIALLY DEFERRED',fk.conname); END LOOP;
END $$;
ALTER TABLE producto_variantes ADD UNIQUE(empresa_id,sucursal_id,producto_id,id);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['venta_items','compra_items','movimientos_inventario'] LOOP
 EXECUTE format('ALTER TABLE %I ADD FOREIGN KEY(empresa_id,sucursal_id,producto_id,variante_id) REFERENCES producto_variantes(empresa_id,sucursal_id,producto_id,id) NOT VALID',t);
 END LOOP;
END $$;
