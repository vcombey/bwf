-- Quote identifiers and values on the server, using a single consistent snapshot.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL search_path = pg_catalog;
SET LOCAL timezone = 'UTC';
SET LOCAL datestyle = 'ISO, YMD';
SET LOCAL standard_conforming_strings = on;
CREATE FUNCTION pg_temp.fixture_rows(t regclass) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  columns text;
  expressions text;
  overriding_clause text;
  tuples text;
  seq regclass;
  sequences text := '';
  value bigint;
  called boolean;
BEGIN
  SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum),
         string_agg(format('quote_nullable(%I)', attname), ' || '', '' || ' ORDER BY attnum),
         CASE WHEN bool_or(attidentity = 'a') THEN ' OVERRIDING SYSTEM VALUE' ELSE '' END
    INTO columns, expressions, overriding_clause
    FROM pg_attribute
    WHERE attrelid = t AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
  IF columns IS NULL THEN
    RAISE EXCEPTION 'No writable columns for %', t;
  END IF;
  EXECUTE format('SELECT string_agg(''  ('' || v || '')'', E'',\n'' ORDER BY v COLLATE "C")
                  FROM (SELECT %s AS v FROM %s) AS rows', expressions, t) INTO tuples;
  FOR seq IN
    SELECT objid::regclass FROM pg_depend
    WHERE refobjid = t AND refclassid = 'pg_class'::regclass AND classid = 'pg_class'::regclass
      AND deptype IN ('a','i') AND objid IN (SELECT oid FROM pg_class WHERE relkind = 'S')
    ORDER BY refobjsubid
  LOOP
    EXECUTE format('SELECT last_value, is_called FROM %s', seq) INTO value, called;
    sequences := sequences || format(E'\nSELECT pg_catalog.setval(%L, %s, %L);', seq::text, value, called);
  END LOOP;
  RETURN coalesce(format(E'INSERT INTO %s (%s)%s VALUES\n', t, columns, overriding_clause) || tuples || ';', '') || sequences;
END
$$;
SELECT coalesce(json_agg(json_build_object(
  'oid', c.oid::text, 'name', c.oid::regclass::text,
  'parents', ARRAY(SELECT confrelid::text FROM pg_constraint
                   WHERE conrelid=c.oid AND contype='f' AND confrelid <> c.oid),
  'statement', pg_temp.fixture_rows(c.oid)
) ORDER BY n.nspname COLLATE "C", c.relname COLLATE "C"), '[]')
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r','p') AND NOT c.relispartition
  AND n.nspname !~ '^pg_' AND n.nspname NOT IN ('information_schema','bwf_runtime')
  AND c.relname NOT IN ('bwf_sessions','bwf_migrations')
  AND NOT EXISTS (SELECT FROM pg_depend WHERE classid='pg_class'::regclass AND objid=c.oid AND deptype='e')
  AND NOT (ARRAY[c.relname::text,n.nspname || '.' || c.relname] && ARRAY[/* exclusions */]::text[]);
COMMIT;
