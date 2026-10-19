DO $$ BEGIN
 IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='minimarket_runtime') THEN CREATE ROLE minimarket_runtime NOLOGIN NOSUPERUSER NOBYPASSRLS; END IF;
 IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='minimarket_identity') THEN CREATE ROLE minimarket_identity NOLOGIN NOSUPERUSER NOBYPASSRLS; END IF;
 IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='minimarket_relay') THEN CREATE ROLE minimarket_relay NOLOGIN NOSUPERUSER NOBYPASSRLS; END IF;
END $$;
GRANT USAGE ON SCHEMA public TO minimarket_runtime,minimarket_identity,minimarket_relay;
GRANT SELECT ON roles,permisos,rol_permisos TO minimarket_runtime,minimarket_identity;
GRANT SELECT,UPDATE ON usuarios TO minimarket_identity;
GRANT SELECT,INSERT,UPDATE,DELETE ON auth_challenges,auth_sessions,mfa_recovery_codes TO minimarket_identity;
GRANT INSERT ON audit_outbox TO minimarket_identity,minimarket_runtime;
GRANT SELECT,UPDATE(entregado_en) ON audit_outbox TO minimarket_relay;
GRANT USAGE,SELECT ON ALL SEQUENCES IN SCHEMA public TO minimarket_runtime;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['usuarios','categorias','proveedores','unidades_medida','productos','producto_variantes','descuentos','cajas','ventas','venta_items','pagos','compras','compra_items','movimientos_inventario','ajustes_inventario','predicciones_ia','sugerencias_recompra','configuracion_negocio','metodos_pago_habilitados','producto_precios'] LOOP
 EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY scope ON %I TO minimarket_runtime USING (empresa_id=nullif(current_setting(''app.empresa_id'',true),'''')::uuid AND sucursal_id=nullif(current_setting(''app.sucursal_id'',true),'''')::uuid) WITH CHECK (empresa_id=nullif(current_setting(''app.empresa_id'',true),'''')::uuid AND sucursal_id=nullif(current_setting(''app.sucursal_id'',true),'''')::uuid)',t);
 EXECUTE format('GRANT SELECT,INSERT,UPDATE,DELETE ON %I TO minimarket_runtime',t);
 END LOOP;
END $$;
CREATE POLICY identity_lookup ON usuarios TO minimarket_identity USING(true) WITH CHECK(true);
REVOKE DELETE ON usuarios,movimientos_inventario,producto_precios,ventas,venta_items,pagos FROM minimarket_runtime;
GRANT SELECT ON empresas,sucursales TO minimarket_runtime;
-- Audit captures only approved scalar metadata, never row snapshots.
CREATE FUNCTION capture_business_audit() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE rowdata jsonb; meta jsonb; action text; uid uuid; BEGIN
 rowdata=CASE WHEN TG_OP='DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END;
 uid=coalesce(nullif(current_setting('app.usuario_id',true),'')::uuid,nullif(rowdata->>'usuario_id','')::uuid);
 meta=jsonb_build_object('resultado','ACEPTADO');
 IF rowdata ? 'estado' THEN meta=meta||jsonb_build_object('estado',rowdata->>'estado'); END IF;
 IF TG_TABLE_NAME IN('ventas','compras') THEN meta=meta||jsonb_build_object('importe',rowdata->>'total','moneda','BOB'); END IF;
 action=upper(TG_TABLE_NAME)||'_'||TG_OP;
 INSERT INTO audit_outbox(usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload)
 VALUES(uid,(rowdata->>'empresa_id')::uuid,(rowdata->>'sucursal_id')::uuid,coalesce(nullif(current_setting('app.solicitud_id',true),'')::uuid,uuid_generate_v4()),action,TG_TABLE_NAME,rowdata->>'id',meta);
 RETURN CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['usuarios','productos','categorias','proveedores','cajas','ventas','compras','movimientos_inventario','ajustes_inventario','predicciones_ia','sugerencias_recompra','configuracion_negocio','metodos_pago_habilitados'] LOOP
 EXECUTE format('CREATE TRIGGER business_audit AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION capture_business_audit()',t);
 END LOOP;
END $$;
CREATE FUNCTION revoke_user_sessions() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.password_hash IS DISTINCT FROM OLD.password_hash AND OLD.password_hash LIKE '$argon2id$%'
 OR NEW.activo IS DISTINCT FROM OLD.activo OR NEW.rol_id IS DISTINCT FROM OLD.rol_id
 OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at THEN NEW.session_version=OLD.session_version+1; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER user_session_version BEFORE UPDATE ON usuarios FOR EACH ROW EXECUTE FUNCTION revoke_user_sessions();
