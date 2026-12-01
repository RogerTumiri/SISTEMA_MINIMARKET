-- JUMBO: evidencia histórica independiente del POS.
ALTER TABLE productos ADD COLUMN stock_requiere_conteo boolean NOT NULL DEFAULT false,
 ADD COLUMN precio_requiere_confirmacion boolean NOT NULL DEFAULT false,
 ADD COLUMN precio_referencia_fecha date;
ALTER TABLE productos ALTER COLUMN unidad_medida_id DROP NOT NULL,
 ALTER COLUMN precio_compra DROP NOT NULL, ALTER COLUMN stock_minimo DROP NOT NULL;
ALTER TABLE producto_precios ALTER COLUMN precio_compra DROP NOT NULL;
ALTER TABLE productos ALTER COLUMN codigo_barras TYPE varchar(200);
CREATE TABLE importaciones_historicas (
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(), empresa_id uuid NOT NULL, sucursal_id uuid NOT NULL,
 sha256 char(64) NOT NULL, archivo text NOT NULL, hoja text NOT NULL, origen text NOT NULL DEFAULT 'JUMBO',
 importado_en timestamptz NOT NULL DEFAULT now(), usuario_id uuid NOT NULL REFERENCES usuarios(id),
 reporte jsonb NOT NULL, UNIQUE(empresa_id,sucursal_id,sha256), UNIQUE(empresa_id,sucursal_id,id),
 FOREIGN KEY(empresa_id,sucursal_id) REFERENCES sucursales(empresa_id,id)
);
CREATE TABLE ventas_historicas (
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(), empresa_id uuid NOT NULL, sucursal_id uuid NOT NULL,
 lote_id uuid NOT NULL, fila integer NOT NULL CHECK(fila>=2), original jsonb NOT NULL,
 estado text NOT NULL CHECK(estado IN ('VALIDA','PENDIENTE','RECHAZADA')), validacion jsonb NOT NULL,
 producto_id uuid, fecha date, codigo text, descripcion text, cantidad numeric, precio_unitario numeric,
 importe numeric, costo_unitario numeric, costo_total numeric,
 UNIQUE(lote_id,fila), FOREIGN KEY(empresa_id,sucursal_id,lote_id) REFERENCES importaciones_historicas(empresa_id,sucursal_id,id),
 FOREIGN KEY(empresa_id,sucursal_id,producto_id) REFERENCES productos(empresa_id,sucursal_id,id),
 CHECK(estado<>'VALIDA' OR (producto_id IS NOT NULL AND fecha IS NOT NULL AND codigo IS NOT NULL AND cantidad>0 AND precio_unitario>=0 AND importe>=0)),
 CHECK(costo_total IS NULL OR costo_total>=0)
);
CREATE INDEX ventas_historicas_producto_fecha ON ventas_historicas(empresa_id,sucursal_id,producto_id,fecha) WHERE estado='VALIDA';
CREATE TABLE datos_demo_retirados (
 venta_id uuid PRIMARY KEY REFERENCES ventas(id), empresa_id uuid NOT NULL, sucursal_id uuid NOT NULL,
 lote_importacion uuid NOT NULL REFERENCES importaciones_historicas(id), retirado_en timestamptz NOT NULL DEFAULT now(),
 motivo text NOT NULL
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['importaciones_historicas','ventas_historicas','datos_demo_retirados'] LOOP
 EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY ambito ON %I TO minimarket_runtime USING (empresa_id=nullif(current_setting(''app.empresa_id'',true),'''')::uuid AND sucursal_id=nullif(current_setting(''app.sucursal_id'',true),'''')::uuid)',t);
 EXECUTE format('GRANT SELECT ON %I TO minimarket_runtime',t);
 END LOOP;
END $$;
CREATE VIEW ventas_analiticas WITH (security_invoker=true) AS
 SELECT vi.id,vi.empresa_id,vi.sucursal_id,vi.producto_id,(v.created_at AT TIME ZONE 'America/La_Paz')::date fecha,
 vi.cantidad,vi.precio_unitario,vi.subtotal importe,
 coalesce(vi.costo_unitario,nullif(vi.precio_costo,0)) costo_unitario,
 round(vi.cantidad*coalesce(vi.costo_unitario,nullif(vi.precio_costo,0)),2) costo_total,
 vi.codigo_barras::text codigo,vi.nombre_producto::text descripcion,'POS'::text origen, v.id venta_id,NULL::uuid lote_id,NULL::integer fila
 FROM venta_items vi JOIN ventas v ON v.id=vi.venta_id WHERE v.estado='COMPLETADA' AND NOT v.es_simulada
 UNION ALL
 SELECT id,empresa_id,sucursal_id,producto_id,fecha,cantidad,precio_unitario,importe,costo_unitario,costo_total,codigo,descripcion,
 'JUMBO',NULL::uuid,lote_id,fila FROM ventas_historicas WHERE estado='VALIDA';
GRANT SELECT ON ventas_analiticas TO minimarket_runtime;
COMMENT ON VIEW ventas_analiticas IS 'Líneas reales POS y JUMBO. Nunca contar filas como tickets. Fechas sin observación son desconocidas.';
