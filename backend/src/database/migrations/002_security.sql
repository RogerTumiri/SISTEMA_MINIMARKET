-- Ejecutar con el migrador, nunca al iniciar una petición.
CREATE TABLE IF NOT EXISTS schema_migrations (nombre text PRIMARY KEY, aplicada_en timestamptz NOT NULL DEFAULT now());
ALTER TABLE usuarios ADD COLUMN session_version integer NOT NULL DEFAULT 0;
ALTER TABLE usuarios ADD COLUMN mfa_secret text;
ALTER TABLE usuarios ADD COLUMN mfa_enabled boolean NOT NULL DEFAULT false;
ALTER TABLE usuarios ADD COLUMN mfa_last_step bigint;
CREATE TABLE auth_challenges (
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(), usuario_id uuid NOT NULL REFERENCES usuarios(id),
 token_hash char(64) NOT NULL UNIQUE, secret_encrypted text,
 session_version integer NOT NULL, intentos smallint NOT NULL DEFAULT 0 CHECK(intentos BETWEEN 0 AND 5),
 expira_en timestamptz NOT NULL, consumido boolean NOT NULL DEFAULT false
);
CREATE INDEX auth_challenges_user ON auth_challenges(usuario_id);
CREATE TABLE auth_sessions (
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(), usuario_id uuid NOT NULL REFERENCES usuarios(id),
 refresh_hash char(64) NOT NULL UNIQUE, session_version integer NOT NULL,
 expira_en timestamptz NOT NULL, revocada boolean NOT NULL DEFAULT false,
 auditor_hasta timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX auth_sessions_user ON auth_sessions(usuario_id);
CREATE TABLE mfa_recovery_codes (
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(), usuario_id uuid NOT NULL REFERENCES usuarios(id),
 code_hash char(64) NOT NULL UNIQUE, usado_en timestamptz
);
INSERT INTO roles(nombre,descripcion) VALUES ('AUDITOR_GENERAL','Consulta exclusiva de auditoría con TOTP') ON CONFLICT(nombre) DO NOTHING;
CREATE OR REPLACE FUNCTION guard_single_auditor() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 PERFORM pg_advisory_xact_lock(771829);
 IF NEW.rol_id=(SELECT id FROM roles WHERE nombre='AUDITOR_GENERAL') AND EXISTS(
 SELECT 1 FROM usuarios WHERE rol_id=NEW.rol_id AND id<>NEW.id) THEN
 RAISE EXCEPTION 'Sólo se permite una cuenta de auditor general';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER single_auditor BEFORE INSERT OR UPDATE OF rol_id ON usuarios FOR EACH ROW EXECUTE FUNCTION guard_single_auditor();
CREATE TABLE audit_outbox (
 id uuid PRIMARY KEY DEFAULT uuid_generate_v4(), usuario_id uuid,
 empresa_id uuid, sucursal_id uuid, solicitud_id uuid NOT NULL,
 ocurrido_en timestamptz NOT NULL DEFAULT clock_timestamp(),
 accion varchar(100) NOT NULL, recurso varchar(80) NOT NULL, recurso_id text,
 payload jsonb NOT NULL DEFAULT '{}' CHECK (octet_length(payload::text)<=65536),
 entregado_en timestamptz
);
CREATE INDEX audit_outbox_pending ON audit_outbox(ocurrido_en,id) WHERE entregado_en IS NULL;
-- Tokens antiguos quedan revocados: los nuevos duran 15 minutos y se validan en DB.
UPDATE refresh_tokens SET revocado=true;
