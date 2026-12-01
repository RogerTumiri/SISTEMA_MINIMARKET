-- Verificación del correo antes del alta o de cambiar la dirección de un usuario.
-- Las cuentas existentes conservan su acceso; NULL no afirma una verificación previa.
ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS email_verificado_en timestamptz;
CREATE TABLE IF NOT EXISTS email_verification_codes (
  id uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  solicitado_por uuid NOT NULL REFERENCES usuarios(id),
  email varchar(150) NOT NULL,
  code_hash char(64) NOT NULL,
  expira_en timestamptz NOT NULL,
  intentos smallint NOT NULL DEFAULT 0 CHECK (intentos BETWEEN 0 AND 5),
  usado_en timestamptz,
  invalidado_en timestamptz,
  creado_en timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS email_verification_email_date ON email_verification_codes(email, creado_en DESC);
CREATE INDEX IF NOT EXISTS email_verification_actor_date ON email_verification_codes(solicitado_por, creado_en DESC);
GRANT SELECT, INSERT, UPDATE ON email_verification_codes TO minimarket_identity;

-- Un código de recuperación enviado a la dirección anterior deja de servir.
CREATE OR REPLACE FUNCTION invalidate_recovery_on_email_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF lower(NEW.email) IS DISTINCT FROM lower(OLD.email) THEN
    UPDATE password_reset_codes SET invalidado_en=now()
      WHERE usuario_id=NEW.id AND usado_en IS NULL AND invalidado_en IS NULL;
    NEW.reset_token=NULL;
    NEW.reset_token_expira=NULL;
    IF NEW.email_verificado_en IS NOT DISTINCT FROM OLD.email_verificado_en THEN
      NEW.email_verificado_en=NULL;
    END IF;
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION invalidate_recovery_on_email_change() FROM PUBLIC;
DROP TRIGGER IF EXISTS invalidate_recovery_on_email_change ON usuarios;
CREATE TRIGGER invalidate_recovery_on_email_change BEFORE UPDATE OF email ON usuarios
FOR EACH ROW EXECUTE FUNCTION invalidate_recovery_on_email_change();
