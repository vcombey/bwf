-- Only these public invalidation topics leave the database. PostgreSQL delivers
-- NOTIFY at commit, including changes made outside the web application.
CREATE FUNCTION journal_notify_refresh() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM pg_notify('bwf_auto_refresh', TG_ARGV[0]);
  RETURN NULL;
END;
$$;

CREATE TRIGGER refresh_articles AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON articles
  FOR EACH STATEMENT EXECUTE FUNCTION journal_notify_refresh('articles');
CREATE TRIGGER refresh_favorites AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON article_favorites
  FOR EACH STATEMENT EXECUTE FUNCTION journal_notify_refresh('favorites');
CREATE TRIGGER refresh_comments AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON article_comments
  FOR EACH STATEMENT EXECUTE FUNCTION journal_notify_refresh('comments');
CREATE TRIGGER refresh_follows AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON follows
  FOR EACH STATEMENT EXECUTE FUNCTION journal_notify_refresh('follows');
CREATE TRIGGER refresh_profiles AFTER INSERT OR UPDATE OF username, bio, image OR DELETE OR TRUNCATE ON users
  FOR EACH STATEMENT EXECUTE FUNCTION journal_notify_refresh('profiles');
