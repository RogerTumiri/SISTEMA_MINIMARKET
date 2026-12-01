-- Datos de las dos sucursales solicitados por el propietario.
-- Se aplica una sola vez; conserva los nombres y perfiles de impresión.
DO $$ DECLARE branch record; BEGIN
 FOR branch IN SELECT id,empresa_id FROM sucursales
 WHERE empresa_id='00000000-0000-4000-8000-000000000001'
 AND id IN ('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003')
 LOOP
  PERFORM set_config('app.empresa_id',branch.empresa_id::text,true),
          set_config('app.sucursal_id',branch.id::text,true);
  INSERT INTO configuracion_negocio(empresa_id,sucursal_id,clave,valor)
  VALUES(branch.empresa_id,branch.id,'direccion','Av. Potosí')
  ON CONFLICT(empresa_id,sucursal_id,clave)
  DO UPDATE SET valor=EXCLUDED.valor,updated_at=now();
  UPDATE configuracion_negocio SET valor='',updated_at=now()
  WHERE empresa_id=branch.empresa_id AND sucursal_id=branch.id
    AND clave IN ('nit','nit_ruc') AND valor<>'';
 END LOOP;
END $$;
