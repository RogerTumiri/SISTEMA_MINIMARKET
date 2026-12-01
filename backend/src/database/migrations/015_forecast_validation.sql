-- Small validation summary only; never persist training series or model binaries.
ALTER TABLE predicciones_ia ADD COLUMN IF NOT EXISTS evaluacion JSONB;
