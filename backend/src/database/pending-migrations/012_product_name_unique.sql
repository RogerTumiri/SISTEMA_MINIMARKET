-- Aplicar únicamente tras resolver el reporte de duplicados; nunca borra datos.
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM productos GROUP BY empresa_id,normalize_product_name(nombre) HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Hay nombres duplicados: revisar product-preflight.json antes de aplicar el índice'; END IF;
END $$;
CREATE UNIQUE INDEX productos_nombre_empresa ON productos(empresa_id,normalize_product_name(nombre));
