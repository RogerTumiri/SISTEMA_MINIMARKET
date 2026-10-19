CREATE EXTENSION IF NOT EXISTS pgcrypto;
DO $$ BEGIN
 IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='minimarket_audit_writer') THEN CREATE ROLE minimarket_audit_writer NOLOGIN NOSUPERUSER NOBYPASSRLS; END IF;
 IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname='minimarket_audit_reader') THEN CREATE ROLE minimarket_audit_reader NOLOGIN NOSUPERUSER NOBYPASSRLS; END IF;
END $$;
CREATE TABLE audit_events (
 secuencia bigint PRIMARY KEY,event_id uuid NOT NULL UNIQUE,event_text text NOT NULL CHECK(octet_length(event_text)<=67584),
 hash_anterior char(64) NOT NULL,hash char(64) NOT NULL,firma char(64) NOT NULL,
 empresa_id uuid,usuario_id uuid,solicitud_id uuid,ocurrido_en timestamptz NOT NULL
);
CREATE INDEX audit_org_time ON audit_events(empresa_id,ocurrido_en);
CREATE INDEX audit_request ON audit_events(solicitud_id);
CREATE INDEX audit_user_time ON audit_events(usuario_id,ocurrido_en);
CREATE FUNCTION deny_audit_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'La auditoría es inmutable'; END $$;
CREATE TRIGGER audit_no_changes BEFORE UPDATE OR DELETE ON audit_events FOR EACH ROW EXECUTE FUNCTION deny_audit_mutation();
CREATE TRIGGER audit_no_truncate BEFORE TRUNCATE ON audit_events FOR EACH STATEMENT EXECUTE FUNCTION deny_audit_mutation();
CREATE FUNCTION audit_head() RETURNS TABLE(secuencia bigint,hash text) LANGUAGE sql SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT e.secuencia,e.hash::text FROM audit_events e ORDER BY e.secuencia DESC LIMIT 1
$$;
CREATE FUNCTION audit_append(eid uuid,content text,seq bigint,prev text,digest_hex text,signature text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE head record; existing record; event jsonb; BEGIN
 PERFORM pg_advisory_xact_lock(889171);
 SELECT * INTO existing FROM audit_events WHERE event_id=eid;
 IF FOUND THEN
   IF existing.event_text<>content THEN RAISE EXCEPTION 'Evento duplicado con contenido diferente'; END IF;
   RETURN existing.secuencia;
 END IF;
 SELECT * INTO head FROM audit_head();
 IF seq<>coalesce(head.secuencia,0)+1 OR prev<>coalesce(head.hash,repeat('0',64)) THEN RAISE EXCEPTION 'Secuencia o hash anterior incorrecto'; END IF;
 IF digest_hex<>encode(digest(seq::text||E'\n'||prev||E'\n'||content,'sha256'),'hex') OR signature!~'^[a-f0-9]{64}$' THEN RAISE EXCEPTION 'Hash inválido'; END IF;
 event=content::jsonb;
 IF event->>'id'<>eid::text OR octet_length((event->'payload')::text)>65536 THEN RAISE EXCEPTION 'Evento inválido'; END IF;
 INSERT INTO audit_events VALUES(seq,eid,content,prev,digest_hex,signature,(event->>'empresa_id')::uuid,(event->>'usuario_id')::uuid,(event->>'solicitud_id')::uuid,(event->>'ocurrido_en')::timestamptz);
 RETURN seq;
END $$;
REVOKE ALL ON audit_events FROM PUBLIC,minimarket_audit_writer;
REVOKE ALL ON FUNCTION audit_append(uuid,text,bigint,text,text,text),audit_head() FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO minimarket_audit_writer,minimarket_audit_reader;
GRANT EXECUTE ON FUNCTION audit_append(uuid,text,bigint,text,text,text),audit_head() TO minimarket_audit_writer;
GRANT SELECT ON audit_events TO minimarket_audit_reader;
