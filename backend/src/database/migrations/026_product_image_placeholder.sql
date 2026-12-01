-- Marca los productos cuya imagen es ILUSTRATIVA (generada con el nombre) y no
-- una foto real. Permite listarlos para fotografiarlos; al subir una foto real
-- la marca se quita. Aditiva: no cambia ninguna imagen ni dato existente.
ALTER TABLE productos ADD COLUMN imagen_ilustrativa boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN productos.imagen_ilustrativa IS 'true: la imagen actual es ilustrativa, falta la foto real del producto.';
CREATE INDEX productos_foto_pendiente ON productos(empresa_id, sucursal_id)
  WHERE deleted_at IS NULL AND (imagen_url IS NULL OR imagen_ilustrativa);

-- Reversión:
-- DROP INDEX IF EXISTS productos_foto_pendiente;
-- ALTER TABLE productos DROP COLUMN imagen_ilustrativa;
