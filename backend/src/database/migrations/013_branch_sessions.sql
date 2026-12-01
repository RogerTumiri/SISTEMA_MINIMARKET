-- A session chooses a branch; the administrator's account never moves.
ALTER TABLE auth_sessions ADD COLUMN sucursal_id uuid REFERENCES sucursales(id);
UPDATE auth_sessions s SET sucursal_id=u.sucursal_id FROM usuarios u WHERE u.id=s.usuario_id;
ALTER TABLE auth_sessions ALTER COLUMN sucursal_id SET NOT NULL;
ALTER TABLE auth_challenges ADD COLUMN sucursal_id uuid REFERENCES sucursales(id);
UPDATE auth_challenges c SET sucursal_id=u.sucursal_id FROM usuarios u WHERE u.id=c.usuario_id;
ALTER TABLE auth_challenges ALTER COLUMN sucursal_id SET NOT NULL;
GRANT SELECT ON sucursales TO minimarket_identity;

-- Business objects remain branch-local; an actor can administer both branches.
ALTER TABLE usuarios ADD CONSTRAINT usuarios_empresa_identity UNIQUE(empresa_id,id);
DO $$ DECLARE fk record; BEGIN
 FOR fk IN SELECT c.conrelid::regclass AS child,c.conname,a.attname AS col
 FROM pg_constraint c JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=c.conkey[3]
 WHERE c.contype='f' AND c.confrelid='usuarios'::regclass AND array_length(c.conkey,1)=3
 LOOP
  EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I',fk.child,fk.conname);
  EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I FOREIGN KEY(empresa_id,%I) REFERENCES usuarios(empresa_id,id)',fk.child,fk.conname,fk.col);
 END LOOP;
END $$;
-- Read administrator names on receipts from either branch, without granting writes.
CREATE POLICY shared_admin_names ON usuarios FOR SELECT TO minimarket_runtime
 USING(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid
 AND rol_id=(SELECT id FROM roles WHERE nombre='ADMINISTRADOR'));
DROP INDEX una_caja_abierta_por_usuario;
CREATE UNIQUE INDEX una_caja_abierta_por_usuario ON cajas(empresa_id,sucursal_id,usuario_id) WHERE estado='ABIERTA';

DROP INDEX productos_codigo_empresa;
DROP INDEX productos_nombre_empresa;
CREATE UNIQUE INDEX productos_nombre_empresa ON productos(empresa_id,sucursal_id,normalize_product_name(nombre)) WHERE deleted_at IS NULL;
DROP INDEX productos_nombre_busqueda;
CREATE INDEX productos_nombre_busqueda ON productos(empresa_id,sucursal_id,normalize_product_name(nombre));
CREATE OR REPLACE FUNCTION find_product_duplicate(product_name text,excluded_id uuid DEFAULT NULL)
RETURNS TABLE(id uuid,nombre varchar,codigo_barras varchar,activo boolean,deleted_at timestamptz,sucursal_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT p.id,p.nombre,p.codigo_barras,p.activo,p.deleted_at,p.sucursal_id FROM productos p
 WHERE p.empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid
 AND p.sucursal_id=nullif(current_setting('app.sucursal_id',true),'')::uuid
 AND normalize_product_name(p.nombre)=normalize_product_name(product_name)
 AND (excluded_id IS NULL OR p.id<>excluded_id)
 ORDER BY p.activo DESC,p.created_at LIMIT 1;
$$;
CREATE OR REPLACE FUNCTION protect_product_name() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=public,pg_temp AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.empresa_id=OLD.empresa_id AND NEW.sucursal_id=OLD.sucursal_id
 AND normalize_product_name(NEW.nombre)=normalize_product_name(OLD.nombre) THEN RETURN NEW; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(NEW.empresa_id::text||NEW.sucursal_id::text||normalize_product_name(NEW.nombre),0));
 IF EXISTS(SELECT 1 FROM productos p WHERE p.empresa_id=NEW.empresa_id AND p.sucursal_id=NEW.sucursal_id
   AND normalize_product_name(p.nombre)=normalize_product_name(NEW.nombre) AND p.id<>NEW.id) THEN
   RAISE EXCEPTION 'Este producto ya existe en esta sucursal' USING ERRCODE='23505',CONSTRAINT='productos_nombre_empresa';
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER productos_nombre_unico ON productos;
CREATE TRIGGER productos_nombre_unico BEFORE INSERT OR UPDATE OF nombre,empresa_id,sucursal_id ON productos
FOR EACH ROW EXECUTE FUNCTION protect_product_name();

UPDATE sucursales SET nombre='Jumbo' WHERE id='00000000-0000-4000-8000-000000000002';
INSERT INTO sucursales(id,empresa_id,nombre) VALUES
 ('00000000-0000-4000-8000-000000000003','00000000-0000-4000-8000-000000000001','Líder');
-- Only neutral configuration is initialized. No stock, photos, customers or sales are copied.
SELECT set_config('app.empresa_id','00000000-0000-4000-8000-000000000001',true),
 set_config('app.sucursal_id','00000000-0000-4000-8000-000000000003',true);
INSERT INTO unidades_medida(nombre,simbolo) VALUES
 ('Unidad','und'),('Kilogramo','kg'),('Gramo','g'),('Litro','L'),('Mililitro','ml'),('Metro','m'),('Caja','cja'),('Docena','doc');
INSERT INTO configuracion_negocio(clave,valor) VALUES
 ('nombre_negocio','Líder'),('direccion',''),('telefono',''),('nit_ruc',''),('email_alertas',''),
 ('porcentaje_iva','13'),('moneda_simbolo','Bs.'),('recibo_mensaje_pie','¡Gracias por su compra!'),('recibo_encabezado','');
INSERT INTO metodos_pago_habilitados(metodo) VALUES('EFECTIVO');
