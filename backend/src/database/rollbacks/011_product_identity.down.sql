DROP TRIGGER IF EXISTS productos_nombre_unico ON productos;
DROP FUNCTION IF EXISTS protect_product_name();
DROP FUNCTION IF EXISTS find_product_duplicate(text,uuid);
DROP INDEX IF EXISTS productos_codigo_empresa;
DROP INDEX IF EXISTS productos_nombre_busqueda;
DROP FUNCTION IF EXISTS normalize_product_name(text);
DELETE FROM schema_migrations WHERE nombre='011_product_identity.sql';
