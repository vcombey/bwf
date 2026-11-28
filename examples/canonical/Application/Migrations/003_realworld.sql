ALTER TABLE users ADD COLUMN username text, ADD COLUMN bio text, ADD COLUMN image text;
UPDATE users SET username = 'user_' || replace(gen_random_uuid()::text, '-', '');
ALTER TABLE users ALTER COLUMN username SET NOT NULL,
  ALTER COLUMN username SET DEFAULT 'user_' || replace(gen_random_uuid()::text, '-', ''),
  ADD CONSTRAINT users_username_key UNIQUE (username);

ALTER TABLE articles ADD COLUMN slug text, ADD COLUMN description text NOT NULL DEFAULT '',
  ADD COLUMN tags text[] NOT NULL DEFAULT '{}', ADD COLUMN updated_at timestamptz;
UPDATE articles SET slug = id, description = left(body, 180), updated_at = created_at;
ALTER TABLE articles ALTER COLUMN slug SET NOT NULL, ALTER COLUMN slug SET DEFAULT gen_random_uuid()::text,
  ALTER COLUMN updated_at SET NOT NULL, ALTER COLUMN updated_at SET DEFAULT now(),
  ADD CONSTRAINT articles_slug_key UNIQUE (slug);
CREATE INDEX articles_timeline ON articles (created_at DESC, id DESC);
CREATE INDEX articles_tags ON articles USING gin (tags);

CREATE TABLE follows (
  follower text REFERENCES users(id) ON DELETE CASCADE,
  followed text REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (follower, followed),
  CHECK (follower <> followed)
);
CREATE INDEX follows_followed ON follows (followed);

CREATE TABLE article_favorites (
  user_id text REFERENCES users(id) ON DELETE CASCADE,
  article_id text REFERENCES articles(id) ON DELETE CASCADE,
  PRIMARY KEY (user_id, article_id)
);
CREATE INDEX article_favorites_article ON article_favorites (article_id);

CREATE TABLE article_comments (
  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  article_id text NOT NULL REFERENCES articles(id) ON DELETE CASCADE,
  author_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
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
