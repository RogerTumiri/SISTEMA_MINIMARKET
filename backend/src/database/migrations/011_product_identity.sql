-- Conserva los duplicados heredados; impide nuevos nombres repetidos.
CREATE FUNCTION normalize_product_name(value text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
 SELECT btrim(regexp_replace(regexp_replace(lower(normalize(value,NFD)),U&'[\0300-\036f]','','g'),'[[:space:]]+',' ','g'));
$$;
CREATE INDEX productos_nombre_busqueda ON productos(empresa_id,normalize_product_name(nombre));
CREATE UNIQUE INDEX productos_codigo_empresa ON productos(empresa_id,codigo_barras) WHERE codigo_barras IS NOT NULL;

CREATE FUNCTION find_product_duplicate(product_name text,excluded_id uuid DEFAULT NULL)
RETURNS TABLE(id uuid,nombre varchar,codigo_barras varchar,activo boolean,deleted_at timestamptz,sucursal_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT p.id,p.nombre,p.codigo_barras,p.activo,p.deleted_at,p.sucursal_id FROM productos p
 WHERE p.empresa_id=nullif(current_setting('app.empresa_id',true),'')::uuid
 AND normalize_product_name(p.nombre)=normalize_product_name(product_name)
 AND (excluded_id IS NULL OR p.id<>excluded_id)
 ORDER BY p.activo DESC,p.created_at LIMIT 1;
$$;
REVOKE ALL ON FUNCTION find_product_duplicate(text,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION find_product_duplicate(text,uuid) TO minimarket_runtime;

CREATE FUNCTION protect_product_name() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path=public,pg_temp AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.empresa_id=OLD.empresa_id
 AND normalize_product_name(NEW.nombre)=normalize_product_name(OLD.nombre) THEN RETURN NEW; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(NEW.empresa_id::text||normalize_product_name(NEW.nombre),0));
 IF EXISTS(SELECT 1 FROM productos p WHERE p.empresa_id=NEW.empresa_id
   AND normalize_product_name(p.nombre)=normalize_product_name(NEW.nombre) AND p.id<>NEW.id) THEN
   RAISE EXCEPTION 'Este producto ya existe' USING ERRCODE='23505',CONSTRAINT='productos_nombre_empresa';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER productos_nombre_unico BEFORE INSERT OR UPDATE OF nombre,empresa_id ON productos
FOR EACH ROW EXECUTE FUNCTION protect_product_name();
