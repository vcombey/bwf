CREATE TYPE typed_sql_test_pair AS (name text, views integer);
CREATE TYPE typed_sql_test_mood AS ENUM ('happy', 'sad', 'neutral');

CREATE TABLE typed_sql_test_authors (id uuid PRIMARY KEY, name text NOT NULL);
CREATE TABLE typed_sql_test_items (
  id uuid PRIMARY KEY,
  author_id uuid REFERENCES typed_sql_test_authors(id),
  name text NOT NULL,
  views integer NOT NULL,
  score double precision,
  tags text[] NOT NULL DEFAULT '{}'
);
CREATE TABLE typed_sql_test_extras (
  id uuid PRIMARY KEY,
  small_count smallint NOT NULL,
  big_count bigint NOT NULL,
  amount numeric,
  payload bytea,
  metadata jsonb,
  created_at timestamptz NOT NULL,
  due_date date,
  active boolean NOT NULL
);
CREATE TABLE typed_sql_test_enum_items (
  id uuid PRIMARY KEY,
  name text NOT NULL,
  mood typed_sql_test_mood NOT NULL,
  opt_mood typed_sql_test_mood
);
CREATE TABLE items (id integer, name text DEFAULT '', views integer, x integer, a text, b text);
CREATE TABLE authors (id integer, name text);
CREATE TYPE my_type AS (name text, views integer);
CREATE TABLE typed_sql_port_defaults (id integer DEFAULT 1, name text DEFAULT '');

INSERT INTO typed_sql_test_authors VALUES
  ('00000000-0000-0000-0000-000000000001', 'Alice'),
  ('00000000-0000-0000-0000-000000000002', 'Bob');
INSERT INTO typed_sql_test_items VALUES
  ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001', 'First', 5, 1.5, ARRAY['red', 'blue']),
  ('10000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001', 'Second', 8, NULL, ARRAY['green']);
INSERT INTO typed_sql_test_extras VALUES
  ('20000000-0000-0000-0000-000000000001', 7, 1000000000, 99.95, '\xDEADBEEF',
   '{"key":"value"}', '2025-06-15 12:00:00+00', '2025-06-15', true);
INSERT INTO typed_sql_test_enum_items VALUES
  ('30000000-0000-0000-0000-000000000001', 'HappyItem', 'happy', 'happy'),
  ('30000000-0000-0000-0000-000000000002', 'SadItem', 'sad', NULL);

CREATE TABLE typed_sql_port_rollback (value int NOT NULL CHECK (value > 0));
CREATE TABLE typed_sql_port_savepoints (value int PRIMARY KEY);
