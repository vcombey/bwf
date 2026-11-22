CREATE FUNCTION bwf_notes_changed() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM pg_notify('bwf_refresh', 'public.notes');
    RETURN NULL;
END
$$;

CREATE TRIGGER bwf_notes_refresh
AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON public.notes
FOR EACH STATEMENT EXECUTE FUNCTION bwf_notes_changed();
