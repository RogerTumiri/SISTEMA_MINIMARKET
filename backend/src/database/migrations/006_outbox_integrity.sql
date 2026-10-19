ALTER TABLE audit_outbox ADD CONSTRAINT audit_payload_fields CHECK(
 jsonb_typeof(payload)='object' AND payload-ARRAY['resultado','importe','moneda','estado','estado_anterior','cantidad','desde','hasta','consultados']='{}'::jsonb);
CREATE FUNCTION protect_outbox() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='UPDATE' AND (to_jsonb(NEW)-'entregado_en')=(to_jsonb(OLD)-'entregado_en') THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'La evidencia outbox no puede alterarse ni eliminarse';
END $$;
CREATE TRIGGER protect_outbox_row BEFORE UPDATE OR DELETE ON audit_outbox FOR EACH ROW EXECUTE FUNCTION protect_outbox();
CREATE TRIGGER protect_outbox_table BEFORE TRUNCATE ON audit_outbox FOR EACH STATEMENT EXECUTE FUNCTION protect_outbox();
