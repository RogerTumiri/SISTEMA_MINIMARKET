-- Una tienda operativa por base. Se conservan identificadores y datos históricos.
-- Si hay más de una activa, detener la migración: nunca elegir ni borrar datos.
-- Excepción: en una base nueva, la migración 013 deja activa la tienda de ejemplo «Líder» sin datos
-- comerciales; se desactiva solo si no tiene usuarios, productos, ventas ni compras.
UPDATE sucursales s SET activa=false
WHERE s.id='00000000-0000-4000-8000-000000000003' AND s.activa
  AND (SELECT count(*) FROM sucursales WHERE activa)>1
  AND NOT EXISTS (SELECT 1 FROM usuarios u WHERE u.sucursal_id=s.id)
  AND NOT EXISTS (SELECT 1 FROM productos p WHERE p.sucursal_id=s.id)
  AND NOT EXISTS (SELECT 1 FROM ventas v WHERE v.sucursal_id=s.id)
  AND NOT EXISTS (SELECT 1 FROM compras c WHERE c.sucursal_id=s.id);
CREATE UNIQUE INDEX sucursales_una_tienda_activa ON sucursales ((true)) WHERE activa;

CREATE FUNCTION enforce_single_store() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 PERFORM pg_advisory_xact_lock(781329);
 IF TG_OP='INSERT' THEN
  IF NOT NEW.activa OR EXISTS(SELECT 1 FROM sucursales) THEN
   RAISE EXCEPTION 'Esta instalación admite una sola tienda independiente' USING ERRCODE='P0001';
  END IF;
 ELSIF NEW.activa IS DISTINCT FROM OLD.activa OR NEW.empresa_id IS DISTINCT FROM OLD.empresa_id THEN
  RAISE EXCEPTION 'No se permite cambiar la tienda de esta instalación' USING ERRCODE='P0001';
 END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION enforce_single_store() FROM PUBLIC;
CREATE TRIGGER single_store_guard BEFORE INSERT OR UPDATE OF activa,empresa_id ON sucursales
FOR EACH ROW EXECUTE FUNCTION enforce_single_store();
COMMENT ON TABLE sucursales IS 'Identidad interna de la tienda independiente. Una sola activa por base; filas antiguas inactivas se conservan por compatibilidad histórica.';
COMMENT ON COLUMN usuarios.sucursal_id IS 'Identificador interno de la tienda de esta instalación, no un selector de múltiples sucursales.';
