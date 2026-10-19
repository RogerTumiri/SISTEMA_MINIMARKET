DROP INDEX IF EXISTS productos_nombre_empresa;
DELETE FROM schema_migrations WHERE nombre='012_product_name_unique.sql';
