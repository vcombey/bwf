# Local development

All commands run from the repository root. Bend module paths should use letters,
digits and underscores: Bend 2.0.20's JavaScript output does not sanitize hyphens
in module names. Import core modules before higher-level modules in aggregate
entrypoints; this compiler also has limitations around aliases in diamond imports.
`tests/All.bend` checks the full public surface together.

Run `npm ci` after cloning the project to install Tailwind and the Journal's
Markdown renderer and sanitizer.
`bwf check`, `bwf dev`, `bwf build`, `bwf serve` and `bwf test` compile
`tailwind/app.css` to `static/app.css` and copy the browser modules for Markdown.
The native server reads assets from
`static/` on each request. Run the executable from the project root and
include the static directory when deploying it. Other public assets placed
there become available as soon as the server can read them.

## OpenAPI URL templates in BSX

Import a local OpenAPI 3.1 YAML or JSON file with a Bend module alias. The Bwf build compiles it in the same staging directory as the views. Install PyYAML with the repository's `requirements.txt`.

```jsx
import ../../docs/examples/articles.openapi.yaml as Api

<form method="post" action={url("/articles/{id}?{page}&{order}")}>
  <input name="title" required />
  <button type="submit">Enregistrer</button>
</form>
```

The path selects an operation together with the form method. A link selects GET. Each placeholder refers to a local Bend variable. In the query, `{order}` stands for `order={order}`, and `order={sort_order}` uses a different local name. Optional parameters take `Maybe<&2, T>`; `None{}` omits the pair. Required parameters take `T`. The URL builder percent-encodes values and serializes parameters in declaration order. Missing required keys, duplicate scalar keys, unknown operations and invalid field names in a closed form are build errors. Place GET form query values in named HTML controls because the browser builds the query on submission.

The imported module exposes `route_updateArticle()` for the Bwf router, `url_updateArticle(...)` for callers writing plain Bend, and typed path, query and URL-encoded form decoders. The same contract supplies `document_json()` for the documentation endpoint. The example uses a nominal `Api.ArticleId`, a checked `Api.UpdateArticlePage` and an enum `Api.ArticleSort`. For dynamic values use `Api.make_ArticleId(text)` and `Api.make_UpdateArticlePage(number)`, which return a Bend Result. Literal values satisfying a nominal type's constraints can use its constructor with `Unit{}` as proof.

This compiler supports local JSON Pointer references, whole-segment captures, scalar query values, flat URL-encoded forms, booleans, strings, string enums, unsigned 32-bit integers with explicit bounds (or format `uint32`), length limits, string exclusions and the slug pattern in the example. Unsupported parameter constraints and serialization styles fail the build. URL templates target literal form methods and internal anchor hrefs. Closed-form field checks cover visible controls and directly called BSX field components. The generated body decoder checks submitted fields, including data from composed components. Responses are generated tagged unions keyed by HTTP status and media type. The compiler supports HTML, text, empty replies, a 303 Location referring to a GET operation, and JSON scalars, arrays and records with required or optional properties. JSON request bodies use the same schema types as JSON responses. A contract can opt into a common reply type for several operations with identical responses using `x-bwf-response-type`.

Provide an exhaustive Bend function `handler(op: Api.Operation) -> Api.Handler(op)` and mount it with `Api.mount(~handler)`. Each branch receives the access context, captures, query record and body specified by its operation. The Journal configures middleware with `x-bwf-access` and serves the same contract at `/docs/openapi.json`. See the [controller walkthrough](controller.md). When a static path such as `/articles/new` shares a prefix with `/articles/{id}`, reserve `new` in the ID schema. The router gives the static segment precedence in either binding order.

Run the example and the positive and negative checks from the project root.

```sh
scripts/bwf build --entry examples/openapi/Article.bsx --output build/article-view
build/article-view
python3 tests/openapi_urls.py
python3 tests/openapi_handlers.py
```

## Isolated database in this checkout

The initial validation created `.bwf/postgres` with PostgreSQL 18.4 and trust
access **over a local Unix socket only**, with no TCP listener. Reuse it with:

```sh
export DATABASE_URL="host=$PWD/.bwf/postgres-socket port=55491 dbname=postgres connect_timeout=3"
# If stopped, use the PostgreSQL version that created the cluster:
pg_ctl -D .bwf/postgres -l .bwf/postgres.log \
  -o "-k $PWD/.bwf/postgres-socket -p 55491 -h ''" start
scripts/bwf migrate
scripts/bwf build
scripts/bwf test
```

If creating a fresh environment, use your own PostgreSQL installation and a
dedicated database. No database download or system installation is implicit.
The test data remains in the isolated database for inspection. Stop only this
cluster with `pg_ctl -D .bwf/postgres stop`; do not stop other project services.

## SQL contracts

Use `value <- sql """ … """` in a `do IO<…>` block in a `.bend` module.
Bwf gets the connection from the function's `Controller.Config`,
`Controller.Context` or `Controller.SignedIn` parameter. In a function
with an explicit connection string, use `value <- sql(database) """ … """`.
A `+` binding lets Bend reuse an affine value such as the context or a
parameter used in more than one interpolation.

Each `${expression}` supplies a typed PostgreSQL value. Use an SQL cast
when the expected type needs to be specified. SQL text, comments, quoted
identifiers and dollar-quoted literals follow PostgreSQL syntax. Inside
those quoted spans and comments, interpolation syntax is literal text.

Typed `Maybe` bindings, `Some{…}` and `None{}` can bind SQL NULL. Lists
bind PostgreSQL arrays. A list binding in `IN (${values})` or
`NOT IN (${values})` becomes `= ANY` or `<> ALL` with a single bound array.
Use a typed local binding for a compound Bend expression whose parameter
shape is ambiguous. Bend checks the generated encoder against that type.

UUID primary and foreign keys produce `Sql.Id<"table">` when PostgreSQL
describes their origin. Plain UUIDs use `Sql.Uuid`. Enums use a distinct
`Sql.Enum<"schema.type">` for each database type and are resolved by name at
runtime. `bytea` uses `Sql.Bytes` with lossless hexadecimal data. JSON and
JSONB decode as `Json.Json` and accept `Sql.JsonText` parameters.

An array result is a list of `Maybe` elements. The outer field can also be
`Maybe` when the whole SQL array can be NULL. One-dimensional arrays are
decoded in PostgreSQL element order. Multidimensional results fail the
runtime contract before commit.

The result is `Result<&2, &2, String, A>`. SQL expressions that can produce
`NULL` have a `Maybe` field. A projection of one column gives a scalar and
multiple columns give a right-nested tuple in SELECT order. This includes
`SELECT *`, `alias.*` and `RETURNING *`, even when joined tables have columns
with the same name. PostgreSQL expands the stars before compilation. The
generated SQL references the tables and columns resolved from the build
schema. An existing executable keeps its column list after additive migrations.

Add `as RecordName` before the SQL string to construct a Bend record directly.
The record must be a non-generic `Data` type with one named-field constructor.
It can be declared in the query's module or imported with an alias.

```bend
type ArticleTitle is Data:
  ArticleTitle{id: String, title: String}

def titles(database: String) -> IO(Sql.Outcome(List<&2, ArticleTitle>)):
  do IO<Sql.Outcome(List<&2, ArticleTitle>)>:
    rows <- sql(database) as ArticleTitle """
      SELECT title, id FROM articles ORDER BY title
    """
    return rows
```

Every field must have exactly one matching SQL result label. Use a SQL alias
to rename a column or disambiguate a join. Bend checks the inferred field types,
including `Maybe` for nullable values. The SQL still determines whether the
result is a list, an optional row, or a single row. The same `as RecordName`
syntax works with `sql` inside `Sql.Session` and with `statement` blocks.

Bwf uses PostgreSQL's resolved expressions to track outer-join nullability,
including self-joins and projections through CTEs and subqueries. Non-null
literals, `EXISTS`, counts, ranking functions and proven `COALESCE` expressions
give non-null values. Equality on all columns of a supported unique key,
`LIMIT 1` without ties and single-row `INSERT … RETURNING` are examples of
queries that give `Maybe` for the row count. An ungrouped `COUNT(*)` gives a
single value when no clause can suppress the row. Unknown cases use lists or
nullable fields. Writes without `RETURNING` yield the PostgreSQL affected-row
count as `Sql.Integer`. `SET CONSTRAINTS ALL` yields `Unit` and applies only
inside its current transaction.

`bwf check`, `build`, `dev` and `serve` apply the migrations to a temporary
PostgreSQL instance when compiling inline SQL. The build connects over a
private local socket and uses PostgreSQL's parsed SQL function bodies to analyze
and expand the statements. This needs PostgreSQL 14 or later at build time.
Outside a SQL session, each block executes in its own transaction and verifies
its result contract before committing.

Migrations are versioned SQL files. The runner takes a transaction-scoped
advisory lock, records SHA-256 checksums, applies each file once and refuses
edits to an already applied migration. A failed migration rolls back the batch.
Migration files must not contain explicit transaction control.

### Transactions, prepared statements and pipelines

Inside `do Sql.Session<A>`, `sql` yields the inferred SQL value directly.
`Sql.transaction(A, pool, action)` checks out one connection and returns
`IO(Sql.Outcome(A))`. An unhandled failure rolls back the transaction. Use
`Sql.Session.fail(A, message)` to roll back from application code.

```python
def author_article_count() -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    email <- sql """SELECT 'reader@example.test'::text"""
    count <- sql """
      SELECT COUNT(*) FROM articles
      JOIN users ON users.id = articles.author_id
      WHERE users.email = ${email}
    """
    return count
```

Run this action from ordinary Bend code with
`Sql.transaction(Sql.Integer, pool, author_article_count())`.

Create a pool once with `Sql.open_pool(database, size)`, share it across
requests, and close it with `Sql.close_pool(pool)` when its owner is done.
`Sql.with_pool(A, database, size, callback)` handles the lifetime for a scoped
job. A full pool makes callers wait for a slot. Acquisition retries time out
after about five seconds. Each connection caches up to 64 server-prepared
statements, indexed by SQL and parameter types. A healthy connection is reused
after rollback. Connections with interrupted protocol state are discarded.

Use `statement """ … """` to build a reusable typed query. Execute it with
`Sql.run(A, pool, statement)` or compose it with `Sql.execute(A, statement)`
inside a session. For independent statements, combine
`Sql.pipeline_statement` and `Sql.pipeline_pair`, and run the result with
`Sql.pipeline(A, commands)` inside the session. Results retain each statement's
type and order. Pipeline mode requires libpq 14 or newer.

`Sql.Session.connection()` gives a cancellation handle for the current
transaction. Another Bend task can call `Sql.cancel(connection)`, for example
after a deadline. Cancellation aborts the transaction and retires its connection
from the pool. This handle expires when the transaction ends. Low-level
`Sql.Session.lift` can run ordinary Bend IO inside the session.

Bwf follows IHP's separation of typed statements, sessions and pipelines,
and uses libpq for execution. [IHP TypedSQL Hasql adapter](https://github.com/digitallyinduced/ihp/blob/ee327fe4c87161fbe8bf2b5c259ba415f586605c/ihp-typed-sql/IHP/TypedSql/Hasql.hs)
· [Hasql pipeline implementation](https://github.com/nikita-volkov/hasql/blob/master/src/library/Hasql/Engine/Contexts/Pipeline.hs)

#### Nested transactions

Within a session, use `Sql.Session.transaction(A, action)` to run an action
on the same PostgreSQL connection inside a new savepoint. Success releases
that savepoint. A failure rolls back to it and propagates to the enclosing
session. The outermost transaction commits all surviving writes together.

Use `Sql.Session.attempt(A, action)` to handle an inner failure and keep
working. It yields `Sql.Outcome(A)` inside the session after PostgreSQL has
restored the savepoint. An aborted subtransaction also yields a failure when
the inner action caught a failed statement and returned normally. Failure
to restore the savepoint aborts the encompassing session. Cancellation
still applies to the whole transaction.

```python
def try_rename(id: String, title: String) -> Sql.Session<Sql.Outcome(Sql.Integer)>:
  update = statement """
    UPDATE articles SET title = ${title} WHERE id = ${id}
  """
  Sql.Session.attempt(Sql.Integer, Sql.execute(Sql.Integer, update))
```

Call `try_rename` inside `do Sql.Session<A>`. The caller can inspect its
`Done` or `Fail` and run more SQL in the outer transaction after either
result. The savepoint lifecycle follows the approach in
[IHP's nested `withTransaction` PR](https://github.com/digitallyinduced/ihp/pull/2868).

### IHP TypedSQL compatibility suite

The pinned IHP port runs in `bwf test` using a disposable PostgreSQL database.
Run it on its own with `python3 tests/ihp_typed_sql.py`. The report keeps
known gaps visible and fails on new errors. Pass `--require-parity` to also
fail on known gaps. The fixture directory records the upstream revision and
the adaptations to Bend. [IHP fixtures](../tests/fixtures/ihp_typed_sql/README.md)

## Runtime configuration

- `DATABASE_URL`: libpq connection configuration. Never commit credentials.
- `BWF_LIBPQ`: optional absolute libpq shared-library path.
- `BWF_LIBCRYPTO`: optional absolute OpenSSL 3 shared-library path.

The reference server uses port 18088. Journal smoke tests launch the same application on an available loopback port. The transport tests use port 18087.
