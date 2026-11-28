# Local development

All commands run from the repository root. Bend module paths should use letters,
digits and underscores: Bend 2.0.20's JavaScript output does not sanitize hyphens
in module names. Import core modules before higher-level modules in aggregate
entrypoints; this compiler also has limitations around aliases in diamond imports.
`tests/All.bend` checks the full public surface together.

## Isolated database in this checkout

The initial validation created `.bwf/postgres` with PostgreSQL 18.4 and trust
access **over a local Unix socket only**, with no TCP listener. Reuse it with:

```sh
export DATABASE_URL="host=$PWD/.bwf/postgres-socket port=55491 dbname=postgres connect_timeout=3"
# If stopped, use the PostgreSQL version that created the cluster:
pg_ctl -D .bwf/postgres -l .bwf/postgres.log \
  -o "-k $PWD/.bwf/postgres-socket -p 55491 -h ''" start
scripts/bwf migrate
scripts/bwf generate
scripts/bwf build
scripts/bwf test
```

If creating a fresh environment, use your own PostgreSQL installation and a
dedicated database. No database download or system installation is implicit.
The test data remains in the isolated database for inspection. Stop only this
cluster with `pg_ctl -D .bwf/postgres stop`; do not stop other project services.

## SQL contracts

Edit `examples/canonical/Application/Queries.json` and run `scripts/bwf generate`
against the migrated schema. Parameter names are listed in positional order.
Alias expressions and duplicate column names. Generated result records and
functions appear in `Application/Queries.bend` and are checked by Bend.

Migrations are versioned SQL files. The runner takes a transaction-scoped
advisory lock, records SHA-256 checksums, applies each file once and refuses
edits to an already applied migration. A failed migration rolls back the batch.
Migration files must not contain explicit transaction control.

## Runtime configuration

- `DATABASE_URL`: libpq connection configuration. Never commit credentials.
- `BWF_LIBPQ`: optional absolute libpq shared-library path.
- `BWF_LIBCRYPTO`: optional absolute OpenSSL 3 shared-library path.

The reference server uses port 18088; transport tests use 18087. Tests start
and stop their own server processes and fail if those ports are occupied.
