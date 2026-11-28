ALTER TABLE users ALTER COLUMN id SET DEFAULT pg_catalog.gen_random_uuid()::text;
ALTER TABLE articles ALTER COLUMN id SET DEFAULT pg_catalog.gen_random_uuid()::text;
