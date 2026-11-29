-- Run as the migration role. NOTIFY carries an identifier rather than row data.
CREATE SCHEMA IF NOT EXISTS bwf_runtime;
CREATE UNLOGGED TABLE IF NOT EXISTS bwf_runtime.change_notifications (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  payload jsonb NOT NULL
);
CREATE INDEX IF NOT EXISTS change_notifications_created_at_idx ON bwf_runtime.change_notifications (created_at);
REVOKE ALL ON bwf_runtime.change_notifications FROM PUBLIC;

CREATE OR REPLACE FUNCTION bwf_notify_table_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  change_id bigint;
BEGIN
  IF position(chr(10) in TG_TABLE_NAME) > 0 THEN
    PERFORM pg_notify('bwf_table_changed', E'\n');
    RETURN NULL;
  END IF;
  IF TG_LEVEL = 'STATEMENT' THEN
    PERFORM pg_notify('bwf_table_changed', TG_TABLE_NAME::text);
    RETURN NULL;
  END IF;

  IF current_setting('bwf.refresh_pruned', true) IS DISTINCT FROM 'yes' THEN
    PERFORM set_config('bwf.refresh_pruned', 'yes', true);
    IF pg_try_advisory_xact_lock(728419322) THEN
      DELETE FROM bwf_runtime.change_notifications WHERE created_at < clock_timestamp() - interval '30 seconds';
    END IF;
  END IF;
  INSERT INTO bwf_runtime.change_notifications (payload) VALUES (jsonb_build_object(
    'table', TG_TABLE_NAME,
    'op', lower(TG_OP),
    'old', CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END,
    'new', CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END
  )) RETURNING id INTO change_id;
  PERFORM pg_notify('bwf_table_changed', TG_TABLE_NAME::text || chr(10) || '@' || change_id::text);
  RETURN NULL;
END
$$;
REVOKE EXECUTE ON FUNCTION bwf_notify_table_change() FROM PUBLIC;

DO $$
DECLARE
  relation record;
  row_level boolean;
BEGIN
  FOR relation IN
    SELECT c.oid, c.oid::regclass AS qualified, c.relname, c.relkind, c.relispartition
    FROM pg_class c
    WHERE c.relnamespace = current_schema()::regnamespace AND c.relkind IN ('r', 'p')
      AND c.relname <> 'bwf_migrations'
  LOOP
    row_level := relation.relkind = 'r' AND NOT relation.relispartition AND relation.relname <> 'bwf_sessions';
    IF NOT EXISTS (SELECT FROM pg_trigger t WHERE t.tgrelid = relation.oid AND t.tgname = 'bwf_table_changed'
                   AND t.tgtype = CASE WHEN row_level THEN 29 ELSE 60 END AND t.tgnargs = 0) THEN
      IF row_level THEN
        EXECUTE format('CREATE OR REPLACE TRIGGER bwf_table_changed AFTER INSERT OR UPDATE OR DELETE ON %s
                        FOR EACH ROW EXECUTE FUNCTION bwf_notify_table_change()', relation.qualified);
      ELSE
        EXECUTE format('CREATE OR REPLACE TRIGGER bwf_table_changed AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON %s
                        FOR EACH STATEMENT EXECUTE FUNCTION bwf_notify_table_change()', relation.qualified);
        IF EXISTS (SELECT FROM pg_trigger t WHERE t.tgrelid = relation.oid AND t.tgname = 'bwf_table_truncated') THEN
          EXECUTE format('DROP TRIGGER bwf_table_truncated ON %s', relation.qualified);
        END IF;
      END IF;
    END IF;
    IF row_level AND NOT EXISTS (SELECT FROM pg_trigger t WHERE t.tgrelid = relation.oid AND t.tgname = 'bwf_table_truncated') THEN
      EXECUTE format('CREATE TRIGGER bwf_table_truncated AFTER TRUNCATE ON %s
                      FOR EACH STATEMENT EXECUTE FUNCTION bwf_notify_table_change()', relation.qualified);
    END IF;
  END LOOP;
END
$$;
