-- Fase 6: índices de JOIN/filtros frecuentes y restricciones de integridad.
-- Aditiva. Cada CHECK se crea NOT VALID y se valida solo si ningún dato
-- existente lo viola; si alguno lo viola queda pendiente (aplica a filas nuevas)
-- y se informa con NOTICE. No se borra ni modifica ningún dato comercial.

-- Índices sobre claves foráneas y filtros usados por listados y reportes.
CREATE INDEX IF NOT EXISTS pagos_venta ON pagos(venta_id);
CREATE INDEX IF NOT EXISTS compra_items_compra ON compra_items(compra_id);
CREATE INDEX IF NOT EXISTS compra_items_producto ON compra_items(producto_id);
CREATE INDEX IF NOT EXISTS compras_fecha ON compras(fecha_compra DESC, created_at DESC);
CREATE INDEX IF NOT EXISTS compras_proveedor ON compras(proveedor_id);
CREATE INDEX IF NOT EXISTS productos_proveedor ON productos(proveedor_id);
CREATE INDEX IF NOT EXISTS lote_consumos_movimiento ON lote_consumos(movimiento_id);
CREATE INDEX IF NOT EXISTS movimientos_producto_fecha ON movimientos_inventario(producto_id, created_at DESC);
CREATE INDEX IF NOT EXISTS movimientos_venta ON movimientos_inventario(venta_id) WHERE venta_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS movimientos_compra ON movimientos_inventario(compra_id) WHERE compra_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS predicciones_producto_fecha ON predicciones_ia(producto_id, fecha_prediccion DESC);
CREATE INDEX IF NOT EXISTS mfa_recovery_codes_usuario ON mfa_recovery_codes(usuario_id);

CREATE FUNCTION pg_temp.add_check(tbl regclass, name text, expr text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = tbl AND conname = name) THEN RETURN; END IF;
  EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I CHECK (%s) NOT VALID', tbl, name, expr);
  BEGIN
    EXECUTE format('ALTER TABLE %s VALIDATE CONSTRAINT %I', tbl, name);
  EXCEPTION WHEN check_violation THEN
    RAISE NOTICE 'Restricción % queda NOT VALID: hay filas existentes que la violan', name;
  END;
END $$;

SELECT pg_temp.add_check('ventas', 'ventas_montos_no_negativos',
  'subtotal >= 0 AND descuento_monto >= 0 AND impuesto_monto >= 0 AND total >= 0');
SELECT pg_temp.add_check('ventas', 'ventas_anulacion_consistente',
  '(estado = ''ANULADA'') = (anulada_en IS NOT NULL)');
SELECT pg_temp.add_check('compras', 'compras_montos_no_negativos',
  'subtotal >= 0 AND impuesto_monto >= 0 AND total >= 0');
SELECT pg_temp.add_check('cajas', 'cajas_montos_no_negativos',
  'monto_apertura >= 0 AND (monto_cierre IS NULL OR monto_cierre >= 0)');
SELECT pg_temp.add_check('cajas', 'cajas_cierre_consistente',
  '(estado = ''CERRADA'') = (hora_cierre IS NOT NULL)');
SELECT pg_temp.add_check('lote_consumos', 'lote_consumos_cantidad_positiva', 'cantidad > 0');
SELECT pg_temp.add_check('ajustes_inventario', 'ajustes_stock_no_negativo',
  'stock_sistema >= 0 AND stock_fisico >= 0');
SELECT pg_temp.add_check('producto_precios', 'producto_precios_no_negativos',
  'precio_compra >= 0 AND precio_venta >= 0');
SELECT pg_temp.add_check('predicciones_ia', 'predicciones_valores',
  'periodo_dias > 0 AND unidades_predichas >= 0');
SELECT pg_temp.add_check('usuarios', 'usuarios_intentos_no_negativos', 'intentos_fallidos >= 0');

-- Correo y usuario únicos sin distinguir mayúsculas ni espacios. Si una
-- instalación ya tiene duplicados, el índice no se crea y se informa.
DO $$ BEGIN
  CREATE UNIQUE INDEX IF NOT EXISTS usuarios_email_normalizado ON usuarios(lower(btrim(email)));
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'usuarios_email_normalizado no creado: hay correos duplicados';
END $$;
DO $$ BEGIN
  CREATE UNIQUE INDEX IF NOT EXISTS usuarios_username_normalizado ON usuarios(lower(btrim(username)));
EXCEPTION WHEN unique_violation THEN
  RAISE NOTICE 'usuarios_username_normalizado no creado: hay usuarios duplicados';
END $$;

-- Los enlaces del flujo de recuperación anterior (reemplazado por los códigos
-- de 021) ya no los acepta ninguna ruta; se anulan para no conservar secretos
-- sin uso. Las columnas se conservan.
UPDATE usuarios SET reset_token = NULL, reset_token_expira = NULL WHERE reset_token IS NOT NULL;

-- Reversión (los datos no cambian salvo los enlaces obsoletos, que no se restauran):
-- DROP INDEX IF EXISTS pagos_venta, compra_items_compra, compra_items_producto, compras_fecha,
--   compras_proveedor, productos_proveedor, lote_consumos_movimiento, movimientos_producto_fecha,
--   movimientos_venta, movimientos_compra, predicciones_producto_fecha, mfa_recovery_codes_usuario,
--   usuarios_email_normalizado, usuarios_username_normalizado;
-- ALTER TABLE ventas DROP CONSTRAINT IF EXISTS ventas_montos_no_negativos, DROP CONSTRAINT IF EXISTS ventas_anulacion_consistente;
-- ALTER TABLE compras DROP CONSTRAINT IF EXISTS compras_montos_no_negativos;
-- ALTER TABLE cajas DROP CONSTRAINT IF EXISTS cajas_montos_no_negativos, DROP CONSTRAINT IF EXISTS cajas_cierre_consistente;
-- ALTER TABLE lote_consumos DROP CONSTRAINT IF EXISTS lote_consumos_cantidad_positiva;
-- ALTER TABLE ajustes_inventario DROP CONSTRAINT IF EXISTS ajustes_stock_no_negativo;
-- ALTER TABLE producto_precios DROP CONSTRAINT IF EXISTS producto_precios_no_negativos;
-- ALTER TABLE predicciones_ia DROP CONSTRAINT IF EXISTS predicciones_valores;
-- ALTER TABLE usuarios DROP CONSTRAINT IF EXISTS usuarios_intentos_no_negativos;
