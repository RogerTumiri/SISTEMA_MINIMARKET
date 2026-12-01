-- Una instalación por negocio; las sucursales son datos administrables.
ALTER TABLE empresas ADD COLUMN direccion text NOT NULL DEFAULT '', ADD COLUMN telefono text NOT NULL DEFAULT '';
ALTER TABLE sucursales ADD COLUMN activa boolean NOT NULL DEFAULT true,
 ADD COLUMN direccion text NOT NULL DEFAULT '', ADD COLUMN telefono text NOT NULL DEFAULT '',
 ADD COLUMN created_at timestamptz NOT NULL DEFAULT now(), ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
UPDATE sucursales s SET direccion=coalesce((SELECT valor FROM configuracion_negocio c WHERE c.empresa_id=s.empresa_id AND c.sucursal_id=s.id AND clave='direccion'),''),
 telefono=coalesce((SELECT valor FROM configuracion_negocio c WHERE c.empresa_id=s.empresa_id AND c.sucursal_id=s.id AND clave='telefono'),'');
CREATE UNIQUE INDEX sucursales_nombre_empresa ON sucursales(empresa_id,lower(btrim(nombre)));
ALTER TABLE empresas ENABLE ROW LEVEL SECURITY;
ALTER TABLE empresas FORCE ROW LEVEL SECURITY;
CREATE POLICY empresa_visible ON empresas TO minimarket_runtime USING(id=nullif(current_setting('app.empresa_id',true),'')::uuid);
ALTER TABLE sucursales ENABLE ROW LEVEL SECURITY;
ALTER TABLE sucursales FORCE ROW LEVEL SECURITY;
CREATE POLICY sucursal_visible ON sucursales TO minimarket_runtime USING(empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid);
CREATE POLICY identity_branches ON sucursales TO minimarket_identity USING(true);

CREATE FUNCTION lock_active_branch(p_id uuid) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 PERFORM id FROM sucursales WHERE id=p_id AND activa
  AND empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid FOR SHARE;
 RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION lock_active_branch(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION lock_active_branch(uuid) TO minimarket_runtime;

-- Privilegios elevados encapsulados: ningún rol de la API recibe INSERT general
-- sobre empresas ni sobre sucursales. Funciones con búsqueda de objetos fija.
CREATE FUNCTION installation_is_pending() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT NOT EXISTS(SELECT 1 FROM empresas) AND NOT EXISTS(SELECT 1 FROM usuarios);
$$;
REVOKE ALL ON FUNCTION installation_is_pending() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION installation_is_pending() TO minimarket_identity;

CREATE FUNCTION initialize_branch(p_company uuid,p_branch uuid,p_name text,p_address text,p_phone text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 INSERT INTO unidades_medida(empresa_id,sucursal_id,nombre,simbolo) VALUES
 (p_company,p_branch,'Unidad','und'),(p_company,p_branch,'Kilogramo','kg'),(p_company,p_branch,'Gramo','g'),
 (p_company,p_branch,'Litro','L'),(p_company,p_branch,'Mililitro','ml'),(p_company,p_branch,'Caja','cja'),(p_company,p_branch,'Docena','doc');
 INSERT INTO configuracion_negocio(empresa_id,sucursal_id,clave,valor) VALUES
 (p_company,p_branch,'nombre_negocio',p_name),(p_company,p_branch,'direccion',p_address),(p_company,p_branch,'telefono',p_phone),
 (p_company,p_branch,'recibo_papel','80mm'),(p_company,p_branch,'recibo_margen_mm','3'),(p_company,p_branch,'recibo_avance_mm','2'),
 (p_company,p_branch,'mensaje_recibo','¡Gracias por su compra!'),(p_company,p_branch,'moneda_simbolo','Bs.');
 INSERT INTO metodos_pago_habilitados(empresa_id,sucursal_id,metodo) VALUES(p_company,p_branch,'EFECTIVO');
END $$;
REVOKE ALL ON FUNCTION initialize_branch(uuid,uuid,text,text,text) FROM PUBLIC;

CREATE FUNCTION initialize_installation(p_business text,p_address text,p_phone text,p_branch text,p_branch_address text,p_branch_phone text,
 p_fullname text,p_username text,p_email text,p_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE company uuid; branch uuid; actor uuid=uuid_generate_v4(); BEGIN
 PERFORM pg_advisory_xact_lock(781329);
 IF NOT installation_is_pending() THEN RAISE EXCEPTION 'La instalación ya está configurada' USING ERRCODE='P0001'; END IF;
 IF length(btrim(p_business)) NOT BETWEEN 1 AND 150 OR length(btrim(p_branch)) NOT BETWEEN 1 AND 150 OR p_hash NOT LIKE '$argon2id$%%' THEN
  RAISE EXCEPTION 'Datos iniciales inválidos' USING ERRCODE='P0001';
 END IF;
 INSERT INTO empresas(nombre,direccion,telefono) VALUES(p_business,p_address,p_phone) RETURNING id INTO company;
 INSERT INTO sucursales(empresa_id,nombre,direccion,telefono) VALUES(company,p_branch,p_branch_address,p_branch_phone) RETURNING id INTO branch;
 PERFORM set_config('app.empresa_id',company::text,true),set_config('app.sucursal_id',branch::text,true),set_config('app.usuario_id',actor::text,true);
 INSERT INTO usuarios(id,rol_id,nombre_completo,username,email,password_hash,empresa_id,sucursal_id)
 SELECT actor,id,p_fullname,p_username,p_email,p_hash,company,branch FROM roles WHERE nombre='ADMINISTRADOR';
 PERFORM initialize_branch(company,branch,p_branch,p_branch_address,p_branch_phone);
 RETURN jsonb_build_object('empresa_id',company,'sucursal_id',branch,'username',p_username);
END $$;
REVOKE ALL ON FUNCTION initialize_installation(text,text,text,text,text,text,text,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION initialize_installation(text,text,text,text,text,text,text,text,text,text) TO minimarket_identity;

CREATE FUNCTION require_business_admin() RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE company uuid=nullif(current_setting('app.empresa_id',true),'')::uuid; BEGIN
 IF NOT EXISTS(SELECT 1 FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE u.id=nullif(current_setting('app.usuario_id',true),'')::uuid
  AND u.empresa_id=company AND u.activo AND u.deleted_at IS NULL AND r.nombre='ADMINISTRADOR') THEN
  RAISE EXCEPTION 'Se requiere administrador del negocio' USING ERRCODE='42501';
 END IF;
 RETURN company;
END $$;
REVOKE ALL ON FUNCTION require_business_admin() FROM PUBLIC;

CREATE FUNCTION save_business(p_name text,p_address text,p_phone text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE company uuid=require_business_admin(); BEGIN
 UPDATE empresas SET nombre=p_name,direccion=p_address,telefono=p_phone WHERE id=company;
 INSERT INTO audit_outbox(usuario_id,empresa_id,solicitud_id,accion,recurso,recurso_id,payload)
 VALUES(nullif(current_setting('app.usuario_id',true),'')::uuid,company,coalesce(nullif(current_setting('app.solicitud_id',true),'')::uuid,uuid_generate_v4()),'NEGOCIO_ACTUALIZADO','empresas',company::text,'{"resultado":"ACEPTADO"}');
END $$;
REVOKE ALL ON FUNCTION save_business(text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION save_business(text,text,text) TO minimarket_runtime;

CREATE FUNCTION save_branch(p_id uuid,p_name text,p_address text,p_phone text,p_active boolean) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE company uuid=require_business_admin(); branch uuid=p_id; previous_active boolean; BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended(company::text,7));
 IF branch IS NULL THEN
  INSERT INTO sucursales(empresa_id,nombre,direccion,telefono) VALUES(company,p_name,p_address,p_phone) RETURNING id INTO branch;
  PERFORM initialize_branch(company,branch,p_name,p_address,p_phone);
 ELSE
  SELECT activa INTO previous_active FROM sucursales WHERE id=branch AND empresa_id=company FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Sucursal no encontrada' USING ERRCODE='P0002'; END IF;
  IF NOT p_active AND previous_active THEN
   IF branch=nullif(current_setting('app.sucursal_id',true),'')::uuid THEN
    RAISE EXCEPTION 'Cambia a otra sucursal antes de desactivar esta' USING ERRCODE='P0001'; END IF;
   IF NOT EXISTS(SELECT 1 FROM sucursales WHERE empresa_id=company AND activa AND id<>branch) THEN
    RAISE EXCEPTION 'Debe quedar al menos una sucursal activa' USING ERRCODE='P0001'; END IF;
   IF EXISTS(SELECT 1 FROM cajas WHERE empresa_id=company AND sucursal_id=branch AND estado='ABIERTA') THEN
    RAISE EXCEPTION 'Cierra las cajas abiertas de la sucursal antes de desactivarla' USING ERRCODE='P0001'; END IF;
   UPDATE auth_sessions SET revocada=true WHERE sucursal_id=branch;
   UPDATE auth_challenges SET consumido=true WHERE sucursal_id=branch;
  END IF;
  UPDATE sucursales SET nombre=p_name,direccion=p_address,telefono=p_phone,activa=p_active,updated_at=now() WHERE id=branch;
  INSERT INTO configuracion_negocio(empresa_id,sucursal_id,clave,valor) VALUES
   (company,branch,'nombre_negocio',p_name),(company,branch,'direccion',p_address),(company,branch,'telefono',p_phone)
   ON CONFLICT(empresa_id,sucursal_id,clave) DO UPDATE SET valor=EXCLUDED.valor,updated_at=now();
 END IF;
 INSERT INTO audit_outbox(usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload)
 VALUES(nullif(current_setting('app.usuario_id',true),'')::uuid,company,branch,coalesce(nullif(current_setting('app.solicitud_id',true),'')::uuid,uuid_generate_v4()),
  CASE WHEN p_id IS NULL THEN 'SUCURSAL_CREADA' ELSE 'SUCURSAL_ACTUALIZADA' END,'sucursales',branch::text,jsonb_build_object('resultado','ACEPTADO','estado',CASE WHEN p_active THEN 'ACTIVA' ELSE 'INACTIVA' END));
 RETURN branch;
END $$;
REVOKE ALL ON FUNCTION save_branch(uuid,text,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION save_branch(uuid,text,text,text,boolean) TO minimarket_runtime;

-- Las ediciones históricas de la pantalla de recibos siguen sincronizadas.
CREATE FUNCTION sync_branch_identity() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF NEW.clave='nombre_negocio' AND btrim(NEW.valor)<>'' THEN UPDATE sucursales SET nombre=NEW.valor,updated_at=now() WHERE id=NEW.sucursal_id AND empresa_id=NEW.empresa_id;
 ELSIF NEW.clave='direccion' THEN UPDATE sucursales SET direccion=NEW.valor,updated_at=now() WHERE id=NEW.sucursal_id AND empresa_id=NEW.empresa_id;
 ELSIF NEW.clave='telefono' THEN UPDATE sucursales SET telefono=NEW.valor,updated_at=now() WHERE id=NEW.sucursal_id AND empresa_id=NEW.empresa_id;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER branch_identity AFTER INSERT OR UPDATE OF valor ON configuracion_negocio FOR EACH ROW EXECUTE FUNCTION sync_branch_identity();
