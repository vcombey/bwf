-- New Bwf migrations install table change triggers for all application tables.
DROP TRIGGER refresh_articles ON articles;
DROP TRIGGER refresh_favorites ON article_favorites;
DROP TRIGGER refresh_comments ON article_comments;
DROP TRIGGER refresh_follows ON follows;
DROP TRIGGER refresh_profiles ON users;
DROP FUNCTION journal_notify_refresh();
