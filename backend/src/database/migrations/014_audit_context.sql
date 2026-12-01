ALTER TABLE audit_outbox DROP CONSTRAINT audit_payload_fields;
ALTER TABLE audit_outbox ADD CONSTRAINT audit_payload_fields CHECK(
 jsonb_typeof(payload)='object' AND payload-ARRAY['resultado','importe','moneda','estado','estado_anterior','cantidad','desde','hasta','consultados','nombre_antes','nombre_despues','nombre_completo_antes','nombre_completo_despues','username_antes','username_despues','rol_id_antes','rol_id_despues','activo_antes','activo_despues','estado_antes','estado_despues','precio_compra_antes','precio_compra_despues','precio_venta_antes','precio_venta_despues','stock_actual_antes','stock_actual_despues','stock_minimo_antes','stock_minimo_despues','imagen_url_antes','imagen_url_despues','cantidad_cambio_antes','cantidad_cambio_despues','monto_cierre_antes','monto_cierre_despues','diferencia_antes','diferencia_despues']='{}'::jsonb);
-- Resolve details on demand; audit stores references and small scalar changes.
CREATE FUNCTION audit_resource_detail(company uuid,branch uuid,resource text,resource_id text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE result jsonb;
BEGIN
 IF resource='ventas' THEN
  SELECT jsonb_build_object('recibo',v.numero_recibo,'fecha',v.created_at,'estado',v.estado,'total',v.total,
   'vendedor',u.nombre_completo,'usuario',u.username,'descuento',v.descuento_monto,
   'productos',(SELECT coalesce(jsonb_agg(jsonb_build_object('producto',i.nombre_producto,'cantidad',i.cantidad,'precio',i.precio_unitario,'subtotal',i.subtotal)),'[]') FROM venta_items i WHERE i.venta_id=v.id),
   'pagos',(SELECT coalesce(jsonb_agg(jsonb_build_object('metodo',p.metodo_pago,'monto',p.monto)),'[]') FROM pagos p WHERE p.venta_id=v.id))
  INTO result FROM ventas v JOIN usuarios u ON u.id=v.usuario_id WHERE v.id::text=resource_id AND v.empresa_id=company AND v.sucursal_id=branch;
 ELSIF resource='compras' THEN
  SELECT jsonb_build_object('fecha',c.created_at,'estado',c.estado,'total',c.total,'usuario',u.username,
   'proveedor',p.nombre_empresa,'productos',(SELECT coalesce(jsonb_agg(jsonb_build_object('producto',pr.nombre,'cantidad',i.cantidad,'precio',i.precio_unitario,'subtotal',i.subtotal)),'[]') FROM compra_items i JOIN productos pr ON pr.id=i.producto_id WHERE i.compra_id=c.id))
  INTO result FROM compras c JOIN usuarios u ON u.id=c.usuario_id LEFT JOIN proveedores p ON p.id=c.proveedor_id
  WHERE c.id::text=resource_id AND c.empresa_id=company AND c.sucursal_id=branch;
 ELSIF resource='productos' THEN
  SELECT jsonb_build_object('producto',nombre,'codigo',codigo_barras,'precio_compra',precio_compra,'precio_venta',precio_venta,'existencias',stock_actual,'minimo',stock_minimo,'activo',activo)
  INTO result FROM productos WHERE id::text=resource_id AND empresa_id=company AND sucursal_id=branch;
 ELSIF resource='usuarios' THEN
  SELECT jsonb_build_object('nombre',u.nombre_completo,'usuario',u.username,'rol',r.nombre,'activo',u.activo,'sucursal',s.nombre)
  INTO result FROM usuarios u JOIN roles r ON r.id=u.rol_id JOIN sucursales s ON s.id=u.sucursal_id
  WHERE u.id::text=resource_id AND u.empresa_id=company;
 ELSIF resource='cajas' THEN
  SELECT jsonb_build_object('usuario',u.username,'apertura',c.hora_apertura,'cierre',c.hora_cierre,'estado',c.estado,
   'monto_apertura',c.monto_apertura,'monto_cierre',c.monto_cierre,'diferencia',c.diferencia)
  INTO result FROM cajas c JOIN usuarios u ON u.id=c.usuario_id WHERE c.id::text=resource_id AND c.empresa_id=company AND c.sucursal_id=branch;
 ELSIF resource='movimientos_inventario' THEN
  SELECT jsonb_build_object('producto',p.nombre,'tipo',m.tipo_movimiento,'cantidad',m.cantidad_cambio,'stock_anterior',m.stock_anterior,'stock_resultante',m.stock_resultante,'usuario',u.username)
  INTO result FROM movimientos_inventario m JOIN productos p ON p.id=m.producto_id JOIN usuarios u ON u.id=m.usuario_id
  WHERE m.id::text=resource_id AND m.empresa_id=company AND m.sucursal_id=branch;
 END IF;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION audit_resource_detail(uuid,uuid,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION audit_resource_detail(uuid,uuid,text,text) TO minimarket_identity;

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
  FOREACH field IN ARRAY ARRAY['nombre','nombre_completo','username','rol_id','activo','estado','precio_compra','precio_venta','stock_actual','stock_minimo','imagen_url','cantidad_cambio','monto_cierre','diferencia'] LOOP
   IF rowdata ? field AND rowdata->field IS DISTINCT FROM previous->field THEN
    meta=meta||jsonb_build_object(field||'_antes',left(previous->>field,160),field||'_despues',left(rowdata->>field,160));
   END IF;
  END LOOP;
 END IF;
 INSERT INTO audit_outbox(usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload)
 VALUES(uid,(rowdata->>'empresa_id')::uuid,(rowdata->>'sucursal_id')::uuid,coalesce(nullif(current_setting('app.solicitud_id',true),'')::uuid,uuid_generate_v4()),upper(TG_TABLE_NAME)||'_'||TG_OP,TG_TABLE_NAME,rowdata->>'id',meta);
 RETURN CASE WHEN TG_OP='DELETE' THEN OLD ELSE NEW END;
END $$;
