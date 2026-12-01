-- Recuperación de contraseña con código de 6 dígitos. Migración ADITIVA.
-- Solo se guarda el HMAC-SHA256 del código; nunca el código en texto plano.
-- Las columnas antiguas usuarios.reset_token/reset_token_expira se conservan.
-- Reversión: DROP TABLE IF EXISTS password_reset_codes;
CREATE TABLE IF NOT EXISTS password_reset_codes (
  id            uuid PRIMARY KEY DEFAULT uuid_generate_v4(),
  usuario_id    uuid NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
  code_hash     char(64) NOT NULL,
  expira_en     timestamptz NOT NULL,
  intentos      smallint NOT NULL DEFAULT 0 CHECK (intentos BETWEEN 0 AND 5),
  usado_en      timestamptz,
  invalidado_en timestamptz,
  creado_en     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS password_reset_codes_usuario
  ON password_reset_codes(usuario_id, creado_en DESC);
-- Solo la cuenta de identidad (autenticación) gestiona los códigos.
GRANT SELECT, INSERT, UPDATE, DELETE ON password_reset_codes TO minimarket_identity;
