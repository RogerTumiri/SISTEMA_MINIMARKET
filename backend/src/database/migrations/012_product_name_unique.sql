-- Los productos retirados conservan su historial; los inactivos sin retirar
-- siguen reservando el nombre y deben reactivarse en lugar de duplicarse.
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM productos WHERE deleted_at IS NULL GROUP BY empresa_id,normalize_product_name(nombre) HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Hay nombres duplicados: revisar product-preflight.json antes de aplicar el índice'; END IF;
END $$;
CREATE UNIQUE INDEX productos_nombre_empresa ON productos(empresa_id,normalize_product_name(nombre)) WHERE deleted_at IS NULL;
