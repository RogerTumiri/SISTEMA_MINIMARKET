-- Registrar cambios de correo y retirada/reactivación sin copiar secretos ni reescribir evidencia previa.
ALTER TABLE audit_outbox DROP CONSTRAINT audit_payload_fields;
ALTER TABLE audit_outbox ADD CONSTRAINT audit_payload_fields CHECK(
 jsonb_typeof(payload)='object' AND payload-ARRAY['resultado','importe','moneda','estado','estado_anterior','cantidad','desde','hasta','consultados','email_antes','email_despues','deleted_at_antes','deleted_at_despues','nombre_antes','nombre_despues','nombre_completo_antes','nombre_completo_despues','username_antes','username_despues','rol_id_antes','rol_id_despues','activo_antes','activo_despues','estado_antes','estado_despues','precio_compra_antes','precio_compra_despues','precio_venta_antes','precio_venta_despues','stock_actual_antes','stock_actual_despues','stock_minimo_antes','stock_minimo_despues','imagen_url_antes','imagen_url_despues','cantidad_cambio_antes','cantidad_cambio_despues','monto_cierre_antes','monto_cierre_despues','diferencia_antes','diferencia_despues']='{}'::jsonb);
CREATE OR REPLACE FUNCTION capture_business_audit() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE rowdata jsonb; meta jsonb; uid uuid; field text; previous jsonb; BEGIN
 rowdata=CASE WHEN TG_OP='DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END;
 previous=CASE WHEN TG_OP='UPDATE' THEN to_jsonb(OLD) ELSE '{}'::jsonb END;
 -- Authentication already emits explicit events. Do not duplicate every TOTP step.
 IF TG_TABLE_NAME='usuarios' AND TG_OP='UPDATE'
 AND (rowdata-'password_hash'-'mfa_secret'-'mfa_enabled'-'mfa_last_step'-'session_version'-'intentos_fallidos'-'bloqueado_hasta'-'ultimo_login'-'reset_token'-'reset_token_expira'-'updated_at')
   =(previous-'password_hash'-'mfa_secret'-'mfa_enabled'-'mfa_last_step'-'session_version'-'intentos_fallidos'-'bloqueado_hasta'-'ultimo_login'-'reset_token'-'reset_token_expira'-'updated_at') THEN RETURN NEW; END IF;
 uid=coalesce(nullif(current_setting('app.usuario_id',true),'')::uuid,nullif(rowdata->>'usuario_id','')::uuid);
 meta=jsonb_build_object('resultado','ACEPTADO');
 IF rowdata ? 'estado' THEN meta=meta||jsonb_build_object('estado',rowdata->>'estado'); END IF;
 IF TG_TABLE_NAME IN('ventas','compras') THEN meta=meta||jsonb_build_object('importe',rowdata->>'total','moneda','BOB'); END IF;
 IF TG_OP='UPDATE' THEN
  FOREACH field IN ARRAY ARRAY['email','deleted_at','nombre','nombre_completo','username','rol_id','activo','estado','precio_compra','precio_venta','stock_actual','stock_minimo','imagen_url','cantidad_cambio','monto_cierre','diferencia'] LOOP
   IF rowdata ? field AND rowdata->field IS DISTINCT FROM previous->field THEN
    meta=meta||jsonb_build_object(field||'_antes',left(previous->>field,160),field||'_despues',left(rowdata->>field,160));
   END IF;
  END LOOP;
 END IF;
 INSERT INTO audit_outbox(usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload)
 VALUES(uid,(rowdata->>'empresa_id')::uuid,(rowdata->>'sucursal_id')::uuid,coalesce(nullif(current_setting('app.solicitud_id',true),'')::uuid,uuid_generate_v4()),upper(TG_TABLE_NAME)||'_'||TG_OP,TG_TABLE_NAME,rowdata->>'id',meta);
 RETURN CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
END $$;

-- Certificar también las filas históricas: nuevas escrituras ya estaban protegidas.
ALTER TABLE productos VALIDATE CONSTRAINT productos_valores;
ALTER TABLE venta_items VALIDATE CONSTRAINT venta_items_valores;
ALTER TABLE compra_items VALIDATE CONSTRAINT compra_items_valores;
ALTER TABLE pagos VALIDATE CONSTRAINT pagos_monto;
ALTER TABLE movimientos_inventario VALIDATE CONSTRAINT movimiento_cuadre;
ALTER TABLE movimientos_inventario VALIDATE CONSTRAINT una_referencia_comercial;
ALTER TABLE venta_items VALIDATE CONSTRAINT venta_items_empresa_id_sucursal_id_producto_id_variante_id_fkey;
ALTER TABLE compra_items VALIDATE CONSTRAINT compra_items_empresa_id_sucursal_id_producto_id_variante_i_fkey;
ALTER TABLE movimientos_inventario VALIDATE CONSTRAINT movimientos_inventario_empresa_id_sucursal_id_producto_id__fkey;
