CREATE FUNCTION audit_queue_status() RETURNS TABLE(pendientes bigint,desde timestamptz,bytes bigint)
LANGUAGE sql SECURITY DEFINER SET search_path=public,pg_temp AS $$
 SELECT count(*) FILTER(WHERE entregado_en IS NULL),min(ocurrido_en) FILTER(WHERE entregado_en IS NULL),pg_total_relation_size('audit_outbox') FROM audit_outbox
$$;
REVOKE ALL ON FUNCTION audit_queue_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION audit_queue_status() TO minimarket_identity;
