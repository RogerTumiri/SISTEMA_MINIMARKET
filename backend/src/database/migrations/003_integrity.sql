-- Preserve existing data: place it in one initial company/branch.
CREATE TABLE empresas(id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),nombre text NOT NULL,moneda char(3) NOT NULL DEFAULT 'BOB');
CREATE TABLE sucursales(id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),empresa_id uuid NOT NULL REFERENCES empresas(id),nombre text NOT NULL,UNIQUE(empresa_id,id));
INSERT INTO empresas(id,nombre) VALUES('00000000-0000-4000-8000-000000000001','Mi Minimarket');
INSERT INTO sucursales(id,empresa_id,nombre) VALUES('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000001','Principal');
CREATE TABLE permisos(codigo text PRIMARY KEY,descripcion text NOT NULL);
CREATE TABLE rol_permisos(rol_id integer REFERENCES roles(id),permiso text REFERENCES permisos(codigo),PRIMARY KEY(rol_id,permiso));
INSERT INTO permisos VALUES('ADMINISTRAR','Administración comercial'),('VENDER','Operar caja y ventas'),('AUDITAR','Consultar auditoría');
INSERT INTO rol_permisos SELECT id,'ADMINISTRAR' FROM roles WHERE nombre='ADMINISTRADOR';
INSERT INTO rol_permisos SELECT id,'VENDER' FROM roles WHERE nombre IN ('ADMINISTRADOR','VENDEDOR');
INSERT INTO rol_permisos SELECT id,'AUDITAR' FROM roles WHERE nombre='AUDITOR_GENERAL';

DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['usuarios','categorias','proveedores','unidades_medida','productos','producto_variantes','descuentos','cajas','ventas','venta_items','pagos','compras','compra_items','movimientos_inventario','ajustes_inventario','predicciones_ia','sugerencias_recompra','configuracion_negocio'] LOOP
 EXECUTE format('ALTER TABLE %I ADD COLUMN empresa_id uuid NOT NULL DEFAULT %L, ADD COLUMN sucursal_id uuid NOT NULL DEFAULT %L',t,'00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002');
 EXECUTE format('ALTER TABLE %I ADD UNIQUE(empresa_id,sucursal_id,id), ADD FOREIGN KEY(empresa_id,sucursal_id) REFERENCES sucursales(empresa_id,id)',t);
 EXECUTE format('ALTER TABLE %I ALTER COLUMN empresa_id SET DEFAULT nullif(current_setting(''app.empresa_id'',true),'''')::uuid, ALTER COLUMN sucursal_id SET DEFAULT nullif(current_setting(''app.sucursal_id'',true),'''')::uuid',t);
 END LOOP;
END $$;
-- Every existing business FK also checks organization and branch.
DO $$ DECLARE fk record; BEGIN
 FOR fk IN SELECT c.conrelid::regclass AS child,c.confrelid::regclass AS parent,a.attname AS col,c.conname
 FROM pg_constraint c JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=c.conkey[1]
 WHERE c.contype='f' AND array_length(c.conkey,1)=1
 AND EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=c.conrelid AND attname='sucursal_id')
 AND EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid=c.confrelid AND attname='sucursal_id')
 LOOP EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I FOREIGN KEY(empresa_id,sucursal_id,%I) REFERENCES %s(empresa_id,sucursal_id,id)',fk.child,left(fk.conname,50)||'_scope',fk.col,fk.parent); END LOOP;
END $$;
ALTER TABLE configuracion_negocio DROP CONSTRAINT configuracion_negocio_clave_key;
ALTER TABLE configuracion_negocio ADD UNIQUE(empresa_id,sucursal_id,clave);
ALTER TABLE productos DROP CONSTRAINT productos_codigo_barras_key;
ALTER TABLE productos ADD UNIQUE(empresa_id,sucursal_id,codigo_barras);
ALTER TABLE producto_variantes DROP CONSTRAINT producto_variantes_codigo_barras_key;
ALTER TABLE producto_variantes ADD UNIQUE(empresa_id,sucursal_id,codigo_barras);
CREATE TABLE metodos_pago_habilitados(
 empresa_id uuid NOT NULL DEFAULT nullif(current_setting('app.empresa_id',true),'')::uuid,
 sucursal_id uuid NOT NULL DEFAULT nullif(current_setting('app.sucursal_id',true),'')::uuid,
 metodo varchar(30) NOT NULL CHECK(metodo IN('EFECTIVO','TARJETA_DEBITO','TARJETA_CREDITO','QR','OTRO')),
 PRIMARY KEY(empresa_id,sucursal_id,metodo),FOREIGN KEY(empresa_id,sucursal_id) REFERENCES sucursales(empresa_id,id));
INSERT INTO metodos_pago_habilitados SELECT empresa_id,sucursal_id,trim(unnest(string_to_array(valor,','))) FROM configuracion_negocio WHERE clave='metodos_pago';
DELETE FROM configuracion_negocio WHERE clave='metodos_pago';
CREATE TABLE producto_precios(
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),empresa_id uuid NOT NULL,sucursal_id uuid NOT NULL,
 producto_id uuid NOT NULL,precio_compra numeric(12,2) NOT NULL,precio_venta numeric(12,2) NOT NULL,
 vigente_desde timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(empresa_id,sucursal_id,producto_id) REFERENCES productos(empresa_id,sucursal_id,id));
INSERT INTO producto_precios(empresa_id,sucursal_id,producto_id,precio_compra,precio_venta) SELECT empresa_id,sucursal_id,id,precio_compra,precio_venta FROM productos;
CREATE FUNCTION guardar_precio() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' OR NEW.precio_compra IS DISTINCT FROM OLD.precio_compra OR NEW.precio_venta IS DISTINCT FROM OLD.precio_venta THEN
 INSERT INTO producto_precios(empresa_id,sucursal_id,producto_id,precio_compra,precio_venta) VALUES(NEW.empresa_id,NEW.sucursal_id,NEW.id,NEW.precio_compra,NEW.precio_venta);
 END IF; RETURN NEW;
END $$;
CREATE TRIGGER producto_precio AFTER INSERT OR UPDATE OF precio_compra,precio_venta ON productos FOR EACH ROW EXECUTE FUNCTION guardar_precio();
ALTER TABLE productos ADD CONSTRAINT productos_valores CHECK(precio_compra>=0 AND precio_venta>=0 AND stock_actual>=0 AND stock_minimo>=0 AND (stock_maximo IS NULL OR stock_maximo>=stock_minimo) AND porcentaje_impuesto BETWEEN 0 AND 100) NOT VALID;
ALTER TABLE venta_items ADD CONSTRAINT venta_items_valores CHECK(cantidad>0 AND precio_unitario>=0 AND precio_costo>=0 AND descuento_item BETWEEN 0 AND precio_unitario AND subtotal>=0) NOT VALID;
ALTER TABLE compra_items ADD CONSTRAINT compra_items_valores CHECK(cantidad>0 AND precio_unitario>=0 AND subtotal>=0) NOT VALID;
ALTER TABLE pagos ADD CONSTRAINT pagos_monto CHECK(monto>=0) NOT VALID;
ALTER TABLE movimientos_inventario ADD CONSTRAINT movimiento_cuadre CHECK(stock_resultante=stock_anterior+cantidad_cambio AND stock_resultante>=0) NOT VALID;
CREATE UNIQUE INDEX una_caja_abierta_por_usuario ON cajas(usuario_id) WHERE estado='ABIERTA';
CREATE SEQUENCE recibo_secuencia;
SELECT setval('recibo_secuencia',GREATEST((SELECT count(*)+1 FROM ventas),1),false);
-- Explicit references replace unconstrained polymorphic references for new movements.
ALTER TABLE movimientos_inventario ADD COLUMN venta_id uuid,ADD COLUMN compra_id uuid;
ALTER TABLE movimientos_inventario ADD FOREIGN KEY(empresa_id,sucursal_id,venta_id) REFERENCES ventas(empresa_id,sucursal_id,id);
ALTER TABLE movimientos_inventario ADD FOREIGN KEY(empresa_id,sucursal_id,compra_id) REFERENCES compras(empresa_id,sucursal_id,id);
UPDATE movimientos_inventario m SET venta_id=v.id FROM ventas v WHERE m.referencia_tipo='VENTA' AND m.referencia_id=v.id;
UPDATE movimientos_inventario m SET compra_id=c.id FROM compras c WHERE m.referencia_tipo='COMPRA' AND m.referencia_id=c.id;
CREATE VIEW inventario_conciliacion AS SELECT p.id,p.empresa_id,p.sucursal_id,p.stock_actual,coalesce(sum(m.cantidad_cambio),0) AS stock_movimientos,p.stock_actual-coalesce(sum(m.cantidad_cambio),0) AS diferencia FROM productos p LEFT JOIN movimientos_inventario m ON m.producto_id=p.id GROUP BY p.id;
-- Baseline difference remains visible for operator reconciliation; never fabricate history.
