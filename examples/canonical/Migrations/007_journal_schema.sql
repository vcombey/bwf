DO $journal$
DECLARE
  uuid_migration text;
BEGIN
  IF NOT EXISTS (SELECT FROM bwf_migrations) THEN
    CREATE TABLE users (
      id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
      email text NOT NULL UNIQUE,
      password_hash text NOT NULL,
      username text NOT NULL UNIQUE DEFAULT 'user_' || replace(gen_random_uuid()::text, '-', ''),
      bio text,
      image text
    );

    CREATE TABLE bwf_sessions (
      token text PRIMARY KEY,
      csrf text NOT NULL,
      user_id uuid REFERENCES users(id) ON DELETE CASCADE,
      expires_at timestamptz NOT NULL
    );
    CREATE INDEX ON bwf_sessions(expires_at);

    CREATE TABLE articles (
      id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),
      author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      title text NOT NULL CHECK (length(trim(title)) > 0 AND length(title) <= 200),
      body text NOT NULL CHECK (length(body) <= 20000),
      created_at timestamptz NOT NULL DEFAULT now(),
      slug text NOT NULL UNIQUE DEFAULT gen_random_uuid()::text,
      description text NOT NULL DEFAULT '',
      tags text[] NOT NULL DEFAULT '{}',
      updated_at timestamptz NOT NULL DEFAULT now(),
      legacy_id text UNIQUE
    );
    CREATE INDEX articles_timeline ON articles (created_at DESC, id DESC);
    CREATE INDEX articles_tags ON articles USING gin (tags);

    CREATE TABLE follows (
      follower uuid REFERENCES users(id) ON DELETE CASCADE,
      followed uuid REFERENCES users(id) ON DELETE CASCADE,
      PRIMARY KEY (follower, followed),
      CHECK (follower <> followed)
    );
    CREATE INDEX follows_followed ON follows (followed);

    CREATE TABLE article_favorites (
      user_id uuid REFERENCES users(id) ON DELETE CASCADE,
      article_id uuid REFERENCES articles(id) ON DELETE CASCADE,
      PRIMARY KEY (user_id, article_id)
    );
    CREATE INDEX article_favorites_article ON article_favorites (article_id);

    CREATE TABLE article_comments (
      id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
      article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
      author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 20000),
      created_at timestamptz NOT NULL DEFAULT now()
    );
    CREATE INDEX article_comments_article ON article_comments (article_id, id);

    CREATE FUNCTION journal_slug(title text) RETURNS text
    LANGUAGE sql VOLATILE AS $$
      SELECT coalesce(nullif(trim(both '-' FROM left(regexp_replace(lower(title), '[^a-z0-9]+', '-', 'g'), 80)), ''),
        'article') || '-' || gen_random_uuid()::text
    $$;

    CREATE FUNCTION journal_tags(tags text) RETURNS text[]
    LANGUAGE sql IMMUTABLE AS $$
      SELECT ARRAY(SELECT DISTINCT btrim(tag) FROM unnest(string_to_array(tags, ',')) tag
        WHERE btrim(tag) <> '' ORDER BY btrim(tag))
    $$;
    RETURN;
  END IF;

  -- Recognize the two prior Journal schemas by the checksums in their migration ledger.
  SELECT sha256 INTO uuid_migration FROM bwf_migrations WHERE name = '006_native_uuid_keys.sql';
  IF uuid_migration = '55aa139934ceb7e8fa747844ccb0bead16d92a380862df3650cf2c925993f4c0' THEN
    RETURN;
  END IF;
  IF uuid_migration IS NOT NULL OR NOT EXISTS (
    SELECT FROM bwf_migrations
    WHERE name = '005_render_subscriptions.sql'
      AND sha256 = 'ee762c69c341043c3648e37b90a695386477ac73c5b01a6e2d16e85c64d7271c'
  ) THEN
    RAISE WARNING 'Unexpected Journal migration history. See the Journal README for the upgrade path.';
    RAISE EXCEPTION 'Journal migration history is incompatible';
  END IF;

  -- Upgrade the previous release while preserving data and old article URLs.
  LOCK TABLE users, articles, bwf_sessions, follows, article_favorites, article_comments
    IN ACCESS EXCLUSIVE MODE;

  CREATE FUNCTION pg_temp.journal_parse_uuid(value text) RETURNS uuid
  LANGUAGE plpgsql IMMUTABLE STRICT AS $$
  BEGIN
    RETURN value::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN NULL;
  END;
  $$;

  CREATE TEMP TABLE journal_uuid_remap (
    entity text,
    old_id text,
    new_id uuid NOT NULL,
    PRIMARY KEY (entity, old_id)
  ) ON COMMIT DROP;

  WITH ids AS (
    SELECT 'users' AS entity, id FROM users
    UNION ALL
    SELECT 'articles', id FROM articles
  ), parsed AS MATERIALIZED (
    SELECT entity, id, pg_temp.journal_parse_uuid(id) AS candidate FROM ids
  ), ranked AS (
    SELECT *, row_number() OVER (
      PARTITION BY entity, candidate ORDER BY (id = candidate::text) DESC, id
    ) AS position
    FROM parsed
  )
  INSERT INTO journal_uuid_remap (entity, old_id, new_id)
  SELECT entity, id,
    CASE WHEN candidate IS NOT NULL AND position = 1 THEN candidate ELSE pg_catalog.gen_random_uuid() END
  FROM ranked WHERE candidate IS NULL OR id <> candidate::text;

  CREATE FUNCTION pg_temp.journal_remap_uuid(kind text, value text) RETURNS uuid
  LANGUAGE plpgsql STABLE STRICT AS $$
  DECLARE
    mapped uuid;
  BEGIN
    SELECT new_id INTO mapped FROM pg_temp.journal_uuid_remap
    WHERE entity = kind AND old_id = value;
    IF FOUND THEN
      RETURN mapped;
    END IF;
    RETURN value::uuid;
  END;
  $$;

  -- Preserve exact old URLs, including UUID strings PostgreSQL canonicalizes.
  ALTER TABLE articles ADD COLUMN legacy_id text UNIQUE;
  UPDATE articles SET legacy_id = id
  WHERE id IN (SELECT old_id FROM journal_uuid_remap WHERE entity = 'articles');

  ALTER TABLE articles DROP CONSTRAINT articles_author_id_fkey, ALTER COLUMN id DROP DEFAULT;
  ALTER TABLE users ALTER COLUMN id DROP DEFAULT;
  ALTER TABLE bwf_sessions DROP CONSTRAINT bwf_sessions_user_id_fkey;
  ALTER TABLE follows DROP CONSTRAINT follows_follower_fkey, DROP CONSTRAINT follows_followed_fkey;
  ALTER TABLE article_favorites DROP CONSTRAINT article_favorites_user_id_fkey,
    DROP CONSTRAINT article_favorites_article_id_fkey;
  ALTER TABLE article_comments DROP CONSTRAINT article_comments_author_id_fkey,
    DROP CONSTRAINT article_comments_article_id_fkey;

  ALTER TABLE users ALTER COLUMN id TYPE uuid USING pg_temp.journal_remap_uuid('users', id),
    ALTER COLUMN id SET DEFAULT pg_catalog.gen_random_uuid();
  ALTER TABLE articles ALTER COLUMN id TYPE uuid USING pg_temp.journal_remap_uuid('articles', id),
    ALTER COLUMN id SET DEFAULT pg_catalog.gen_random_uuid(),
    ALTER COLUMN author_id TYPE uuid USING pg_temp.journal_remap_uuid('users', author_id);
  ALTER TABLE bwf_sessions ALTER COLUMN user_id TYPE uuid USING pg_temp.journal_remap_uuid('users', user_id);
  ALTER TABLE follows ALTER COLUMN follower TYPE uuid USING pg_temp.journal_remap_uuid('users', follower),
    ALTER COLUMN followed TYPE uuid USING pg_temp.journal_remap_uuid('users', followed);
  ALTER TABLE article_favorites ALTER COLUMN user_id TYPE uuid USING pg_temp.journal_remap_uuid('users', user_id),
    ALTER COLUMN article_id TYPE uuid USING pg_temp.journal_remap_uuid('articles', article_id);
  ALTER TABLE article_comments ALTER COLUMN author_id TYPE uuid USING pg_temp.journal_remap_uuid('users', author_id),
    ALTER COLUMN article_id TYPE uuid USING pg_temp.journal_remap_uuid('articles', article_id);

  ALTER TABLE articles ADD FOREIGN KEY (author_id) REFERENCES users(id) ON DELETE CASCADE;
  ALTER TABLE bwf_sessions ADD FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE;
  ALTER TABLE follows ADD FOREIGN KEY (follower) REFERENCES users(id) ON DELETE CASCADE,
    ADD FOREIGN KEY (followed) REFERENCES users(id) ON DELETE CASCADE;
  ALTER TABLE article_favorites ADD FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    ADD FOREIGN KEY (article_id) REFERENCES articles(id) ON DELETE CASCADE;
  ALTER TABLE article_comments ADD FOREIGN KEY (author_id) REFERENCES users(id) ON DELETE CASCADE,
    ADD FOREIGN KEY (article_id) REFERENCES articles(id) ON DELETE CASCADE;

  DROP FUNCTION pg_temp.journal_remap_uuid(text, text);
  DROP FUNCTION pg_temp.journal_parse_uuid(text);

  INSERT INTO bwf_migrations (name, sha256)
  VALUES ('006_native_uuid_keys.sql', '55aa139934ceb7e8fa747844ccb0bead16d92a380862df3650cf2c925993f4c0');
END;
$journal$;
