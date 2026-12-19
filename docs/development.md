# Local development

Run the framework commands in this guide from the repository root. For an
independent application, see the [Journal example](../examples/canonical/README.md).
Bend module paths should use letters, digits and underscores.
Import core modules before higher-level modules in aggregate
entrypoints; this compiler also has limitations around aliases in diamond imports.
`tests/All.bend` checks the full public surface together.

Run `npm ci` after cloning the project to install Tailwind and the Journal's
Markdown renderer and sanitizer.
`bwf dev`, `bwf build`, `bwf serve` and `bwf test` compile
`tailwind/app.css` to `static/app.css` and copy the browser modules for Markdown.
Both targets read assets from
`static/` on each request. Run the executable from the project root and
include the static directory when deploying it. Other public assets placed
there become available as soon as the server can read them.

Native `bwf build`, `bwf dev` and `bwf serve` reuse the existing executable
when the generated Bend sources, native effects and toolchain match its last
successful build. For the default Journal entry, Bwf can also reuse the
executable before staging when its local source tree and migration inputs
match. Other entries compare their staged code. Use `--fresh` to run a full
build. A source edit that changes the generated program invokes Bend again.

## Diagnose a request with the server log

Capture the server's JSON Lines output while you reproduce the problem. The
terminal still shows compiler diagnostics. The same commands work with
`bwf serve` and with either runtime target.

```sh
scripts/bwf dev > server.jsonl
```

In a second terminal, find failed requests and copy a request ID to see its
related errors. These commands use `jq`.

```sh
jq -c 'select(.["http.response.status_code"] >= 500)' server.jsonl
jq -c --arg id 'REQUEST_ID' 'select(.request_id == $id)' server.jsonl
```

Every framework event includes a UTC `timestamp`, a `severity_text` and an
`event_name`. Applications that write their own text to stdout share this stream.

| Event | When BWF emits it |
| --- | --- |
| `server.listening` | The HTTP listener is ready. `server.port` is the configured port. |
| `http.request.completed` | The server sent the HTTP response. Includes the numeric status and elapsed `duration_ms`. Statuses of 500 or higher have severity `ERROR`. |
| `http.request.interrupted` | Sending the response failed. Includes the duration and `error.type`. |
| `server.error` | The framework detected an internal failure. During a request, `request_id` links the failure to its HTTP outcome. |

For a routed request the duration runs from dispatch until the response write
finishes. The method is recorded when available. `http.route` is the router's
declared pattern and is omitted when no route matches. URLs, query strings,
headers, bodies and raw SQL error messages are excluded. Static asset transfers
and WebSocket refresh traffic are outside the HTTP request log.

## Edit the running Journal

Run `scripts/bwf dev` from the repository root with Bun on PATH. Bwf installs
the checksum-verified Bend 2.0.41 release under `.bwf/toolchains`, compiles
the Journal to `build/dev-app.js` and starts Bun. Routes, controllers, views,
SQL decoders and sessions execute as JavaScript. Five effects for HTTP,
PostgreSQL and cryptography use the same C implementations as native Bend.
The build compiles these into a Node-API module alongside the script. Keep
the script and its matching `bwf-effects-*.node` together if moving the build.
Rebuild this module on the destination platform. The JS toolchain uses a local
copy of Bend’s Base library with a tail-recursive `List.length` for large
result sets. The release compiler and its original Base stay available for native builds.

Saving a change to an HTML view, including its literal text, triggers a checked
application build and restarts the server. Bend, SQL and controller edits use
the same path. The previous worker continues serving during compilation.
If the build fails, the watcher prints the error and keeps serving the last
successful version until the edit is fixed.

```sh
scripts/bwf dev --target native           # develop using the native executable
scripts/bwf build --target js             # write build/app.js and its effects module
bun build/app.js                          # with DATABASE_URL exported for a migrated database
scripts/bwf check --entry examples/canonical/routes/login/get.bend
tests/run-bend DevReload --target js --controller
tests/run-bend DevBench --target both --samples 12 --csv build/recompile.csv
```

`scripts/bwf build` produces the optimized native executable by default.
`scripts/bwf test --target js` runs the Bun integration tests against a
temporary database initialized with Journal fixtures. The reload benchmark creates
its own Journal copy and database and checks the HTTP response after each save. The fixtures share the installed compiler and content-addressed Bwf tools. Each run builds the application from scratch.

## Static entry points

A static entry point calls `StaticSite.export` with a request handler and
the public paths to render. Select paths that can return a complete HTML page
for an anonymous GET at build time. List each concrete path for a parameterized
route. The export accepts HTTP 200 HTML responses.

```bend
import Base
import bend-web-framework@0.1.2.0/StaticSite.bend as StaticSite
import ./main.bend as App

def main() -> IO(Unit):
  StaticSite.export(~App.app, ["/", "/about", "/articles/first-post"])
```

Save that entry as `static.bend` in a Bwf application and run
`bwf static --output build/site`. Use `--entry` to select another entry.
The renderer runs on Bun by default. Use `--target native` to build a native
renderer.
From the framework checkout, `bwf static` defaults to
[`guide/Static.bend`](../guide/Static.bend), which uses the guide's chapter catalog
to enumerate both languages.

The [Journal explorer](../guide/Explorer.bend) at `/code` reads the sources in
`examples/canonical`. Both `scripts/bwf guide` and the default framework export
check Journal to regenerate its Bend modules, then package the source browser
and download. Install PostgreSQL server tools and set `BWF_PG_BIN` to their
directory if they are outside `PATH`. The check uses an isolated database.
Rerun the command after editing Journal. The deployed site serves static files.

The export writes a directory index for each path, copies the app's public
`static/` directory and adds `.nojekyll` for GitHub Pages. It adjusts internal
HTML links and asset URLs to `--base-path`. Use asset-relative URLs within CSS
and JavaScript so they work under the same prefix. Build-time paths omit query
strings. Interactions that need them can use client-side code or link to a
running service. A successful export replaces a previous Bwf export at that
location.

## Framework package and development typechecking

Use Bend 2.0.41 to import the [BendHub package](https://hub.bend-lang.com/n/bend-web-framework).
The starter, Journal and generated modules use the same release.

```bend
import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import ./Gen/Types.bend as Gen
```

Bend resolves the version, checks the package hash and downloads the modules
and C/JS effects on first use. Applications use `.bwf/bend-lib` by default.
Set `BEND_LIB` to share a cache or use `--framework-package` to select the
project cache in this checkout. Keep relative imports for application files
and generated modules. Use `{@Htmx.assets()}` to insert a package function’s
HTML result in markup. The view compiler infers return types from local sources.

### Publishing the framework

Run `python3 scripts/bendhub.py` from the repository root to prepare a flat
package, print its hash and check C and JavaScript emission. Only the release
step flattens the module tree. The application compiler passes package imports
directly to Bend except for the session modules described below. The release
includes the MIT license and the effects referenced by the library. It excludes
the CLI, browser assets and application code.

Use `--install .bwf/bend-lib` for an offline preview by hash. A local change to
`libs/` or `src/Bwf/` does not change a published version. To cut a new release,
add `--publish --name bend-web-framework@X.Y.Z.W` after reviewing the package.
Publication is public and permanent. Update the version together across the
generators, templates, examples, tests, and guide. Run `bwf check` to regenerate
the application modules.

Run `python3 tests/bendhub.py` to verify the released version from an empty
Bend cache. It checks the hash, runs a plain Bend program, then disables hub
access for the starter’s sync and typecheck. If a first download fails, retry
the build. Bend verifies every file before populating its package cache.
The compiler launcher defaults to `BUN_CONFIG_MAX_HTTP_REQUESTS=8` for the first download
and honors an existing value. Use the same setting with standalone Bend if
a connection stalls while fetching the package.

### Session identity

When an application imports session APIs and has migrations, BWF checks the
migrated schema even if the entry has no SQL block. A validated single-column
UUID foreign key from `bwf_sessions.user_id` to one table selects the same
`Sql.Id<table>` as TypedSQL. Without a unique target, the ID stays a `String`.
Pass the typed ID directly to `Contract.SignIn`. Remove any manual `Sql.Id`
construction around the value read from `Controller.SignedIn`.

BWF generates the key codec and stages the dependent framework modules under
`BwfSession/` in the isolated build tree. Both the router and the application
use these modules. The package cache and the imports saved in `Gen/` stay
portable. Use `bwf check` to check against the application's migrations.

### Development typechecking

During development a persistent compiler process keeps the checked declarations
of Base and the framework package in memory. It verifies them at startup and
again when the imported framework sources or package identity change.
With `bwf dev --target js`, the worker also reuses unchanged application
modules, checked declarations and JavaScript functions. It tracks reads and
reductions during typechecking. A record layout change triggers a full
application check. If the library cannot be verified independently, Bend
checks the whole program.

Changing an OpenAPI contract regenerates its types, forms and document.
The document lives in a separate development module so a title edit can
reuse the typed declarations. TypedSQL tracks the source of each query
and its projected records. A migration invalidates all SQL results.
The server keeps serving the last successful build until a new build
passes validation and still matches the current sources.

The watcher reports the number of declarations reused and checked, and the
time spent checking after parsing. Restarting the watcher starts a new cache.
The first cached build installs four checksum-verified compiler sources from
the pinned Bend release. Both JavaScript and native development use Bun to run
this checker. Standalone `bwf check` and `bwf build` use the pinned Bend
toolchain.
Pass `--no-typecheck-cache` to the reload benchmark for an HTTP comparison
with stock Bend using the same framework package.

```sh
scripts/bwf check --framework-package --entry main.bend
scripts/bwf build --target js --framework-package
tests/run-bend DevReload --target js --controller --no-typecheck-cache
```

## Generated application modules

```bend
import ./Gen/Types.bend as Gen
import ./Gen/Routes.bend as GenRoutes
import ./Gen/Messages.bend as GenMessages
```

These examples use paths relative to `main.bend`. A controller in `routes/register/post.bend` uses `import ../../Gen/Types.bend as Gen`. The alias is an ordinary Bend identifier. `bwf sync` calculates the path for new controllers.

During a build or `bwf check`, Bwf writes the generated modules used by the application to `Gen/`. Add `/Gen/` to the project’s `.gitignore`. The inputs are the application contract (`openapi.yaml`, `openapi.yml` or `openapi.json`), controllers, `messages.mf2.json` and the migrated database. Edit those inputs to change the generated code. The existing direct YAML imports still work.

### Sharing a column type

Each column in the generated database model has its own Bend type. For example,
`Gen.Article.title(row)` returns a `Gen.ArticleTitle`. TypedSQL rejects a
`Gen.ArticleBody` or a raw string in `SET title = ${title}`. Use
`Gen.make_ArticleTitle(text)` to validate a new title. A compatible foreign key
reuses the referenced column type. For arrays, the column type applies to the
elements. Nullability remains explicit through `Maybe`.

Bwf generates `Gen/Db.openapi.yaml` from the migrated database. Reference
a column schema in the application contract to share its type with TypedSQL.

```yaml
components:
  schemas:
    CommentId:
      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleCommentId'
      minimum: 1
```

The public schema keeps the name `CommentId`. In Bend the path parameter,
the SQL column and the URL builder all use `Gen.ArticleCommentId`. Bwf
resolves the reference in the published document. The common constraints
apply to HTTP input and SQL reads. To narrow an input only, reference the
local component and add a constraint, as Journal does for `AccountUsername`.

If two definitions would produce the same name, rename the OpenAPI
component and update its references. Journal uses `Gen.Article` for the
table and `Gen.ArticleDetails` for the response with a nested author.

## OpenAPI URL templates in inline HTML

For a second contract, import a local OpenAPI 3.0.x, 3.1.x or 3.2.x YAML or JSON file with a Bend module alias. The Bwf build compiles it in the same staging directory as the views. YAML imports use the native Bend reader and require the libyaml library and development headers.

```jsx
import ../../docs/examples/articles.openapi.yaml as Gen

<form method="post" action={url("/articles/{id}?{page}&{order}")}>
  <input name="title" required />
  <button type="submit">Enregistrer</button>
</form>
```

The path selects an operation together with the form method. A link selects GET. Each placeholder refers to a local Bend variable. In the query, `{order}` stands for `order={order}`, and `order={sort_order}` uses a different local name. Optional parameters take `Maybe<&2, T>`; `None{}` omits the pair. Required parameters take `T`. The URL builder percent-encodes values and serializes parameters in declaration order. Missing required keys, duplicate scalar keys, unknown operations and invalid field names in a closed form are build errors. Place GET form query values in named HTML controls because the browser builds the query on submission.

The imported module exposes `route_updateArticle()` for the Bwf router and typed path, query and URL-encoded form decoders. Use `url("/articles/{id}")` for a GET link or redirect. A form with `method="post"` checks its `action={url("/articles/{id}?{page}&{order}")}` against the POST operation. The same module supplies `document_json()` for Swagger UI or a JSON download route. The example uses a nominal `Gen.ArticleId`, a checked `Gen.UpdateArticlePage` and an enum `Gen.ArticleSort`. For dynamic values use `Gen.make_ArticleId(text)` and `Gen.make_UpdateArticlePage(number)`, which return a Bend Result. Literal values satisfying a nominal type's constraints can use its constructor with `Unit{}` as proof.

The compiler resolves local JSON Pointers and generates URL builders for whole-segment captures, scalar query parameters, repeated form-style query keys and flat URL-encoded forms. The supported refinements include integer bounds, string length, string enums, exclusions and the slug pattern in the example. URL templates target literal form methods and internal anchor hrefs. Closed-form field checks cover visible controls and directly called HTML field components. The body decoder also checks submitted fields at runtime.

Responses are Bend variants keyed by HTTP status and media type. Supported outputs include HTML, text, empty replies, typed 303 redirects to GET operations and JSON. JSON inputs and outputs share component types. Each operation gets its own response type from `operationId`. For example, `home` generates `Gen.HomeResponse`. Sharing response definitions does not make the types interchangeable. For nullability, numbers, dictionaries, unions, format semantics and measured coverage, see [OpenAPI compatibility](openapi-compatibility.md).

Import `./Gen/Routes.bend as GenRoutes` in your entry point to pass `GenRoutes.endpoints()` to `Router.dispatch`. In Journal, pass `GenRoutes.endpoints(locale)` because the [registration view](../examples/canonical/routes/register/get.bend) uses `GenMessages.Locale`. The [entry point](../examples/canonical/main.bend) resolves it once with `I18n.for_request`. Each OpenAPI path and HTTP verb maps to a `.bend` file under `routes/` (one verb per file, using `_param` for path captures, such as `routes/articles/post.bend` or `routes/article/_slug/get.bend`). Its `action` function receives the access context, captures, query record, and body specified by the operation, and any `.bend` file can embed inline HTML directly. `bwf check` rejects missing or orphan verb files under `routes/`. For manual assembly, pass an exhaustive `handler(op: Gen.Operation) -> Gen.Handler(op)` to `Gen.mount(~handler)`. See the [controller walkthrough](controller.md).

When a static path such as `/articles/new` shares a prefix with `/articles/{id}`, reserve `new` in the ID schema. The router gives the static segment precedence in either binding order.

Run the example and the positive and negative checks from the project root.

```sh
scripts/bwf build --entry examples/openapi/Article.bend --output build/article-view
build/article-view
tests/run-bend OpenApiTests urls
tests/run-bend OpenApiTests handlers
```

## Serve Swagger UI

1. Add a GET operation with a `200` HTML response to your OpenAPI file.
   Use `security: []` for public access or `security: [{Session: []}]` to require
   a signed-in user. [Define the session cookie](openapi-compatibility.md#session-authentication) once under `components.securitySchemes`.
2. In your action, import `SwaggerUi` and return
   `SwaggerUi.view(Gen.document_json())` as the body of the operation's HTML
   response. To enable **Try it out** for specific HTTP methods, use
   `SwaggerUi.view_with_methods(Gen.document_json(), ["GET"])` with your list.
3. Run `npm ci` and `scripts/bwf dev`, then open the path you declared.
   In the Journal, visit [`/docs`](http://127.0.0.1:18088/docs) and try
   `GET /healthz`. The response is `200` with body `ok`.

The Swagger view supplies its own `<html>` root, and Bwf renders it directly
through the same router as your other pages. It loads its JavaScript and CSS
from the same origin and embeds the full contract in the HTML response. To
serve the raw JSON too, declare a separate GET operation that returns
`Gen.document_json()` as `application/json` and set its OpenAPI `security` policy.

[Journal contract](../examples/canonical/openapi.yaml) ·
[Journal entry point](../examples/canonical/main.bend)

## Serve HTML and JSON from one action

Declare `text/html` and `application/json` under the same status in
`responses`. Set the HTML schema to `type: string` and supply the schema of
the JSON value. Bwf passes the negotiated format to your action after its
context. Import `Accept` and match on `Accept.Html{}` or `Accept.Json{}`.
The return type takes the format as a parameter, for example
`IO(Gen.ArticleResponse<format>)`.

Return the status constructor with the body for the selected format. In the
Journal, `Gen.Article200` takes the HTML view in the HTML branch and an
`Gen.ArticleDetails` in the JSON branch. Put the title and other page metadata in
the view’s `<head>`. You can do work specific to a format inside its branch.
The Journal loads comments for HTML.

Bwf honors `Accept` weights and media ranges, with HTML as the default when
there is no preference between the two. If neither representation is acceptable,
Bwf returns `406` before running the action. It adds `Accept` to `Vary`.
BWF applies layouts to direct HTML visits, history restores and ordinary
boosted navigation. A targeted HTMX request receives the action’s HTML
without its layout. The controller always uses the same HTML constructor.
In Journal, the page link points to `/?page=1` and HTMX fetches `/feed?page=1`
to replace just the list. Only the full home page queries popular tags.

Try the two representations at the same Journal URL. Replace `ARTICLE_SLUG`
with the slug of an existing article.

```sh
curl -H 'Accept: text/html' http://127.0.0.1:18088/article/ARTICLE_SLUG
curl -H 'Accept: application/json' http://127.0.0.1:18088/article/ARTICLE_SLUG
```

[Journal contract](../examples/canonical/openapi.yaml) ·
[Article controller](../examples/canonical/routes/article/_slug/get.bend)

To generate Bend types for component schemas used only by application code,
list their names in `x-bwf-models` at the top level of the OpenAPI document.
Bwf also generates their JSON codecs. The Journal uses these types in its
views and TypedSQL queries. For example, its settings query selects into
`Gen.AccountSettings`, and the settings view takes that same record. For the
nested article model, TypedSQL maps column aliases such as `"article.author.username"`
to fields in the nested record.

## Local databases in this checkout

Run `scripts/bwf dev` to start Journal and `scripts/bwf db console` to inspect
the local data. `scripts/bwf db check` validates the migrations and fixtures in a
separate cluster. Run `python3 -B tests/database.py` to exercise the database
commands in a disposable project, including a reset during development.
See the [database command reference](cli.md#local-databases-and-fixtures).

## SQL contracts

Outside a SQL session, `sql """ … """` produces an `IO(Sql.Outcome(A))`.
You can return it from a function, assign it to a local name, or pass it
directly to a helper such as `Action.attempt`. The query runs when the IO
step executes. In a `do IO<…>` block, `value <- sql """ … """` runs the
query at that step and Bwf supplies the type of `value`.

The Journal server opens an application pool with up to 20 PostgreSQL connections.
Controllers and helpers can use `sql` directly. Each ordinary query borrows a
connection for one transaction and returns it to the pool. When several helpers
must commit together, define them as `Sql.Session<A>` actions and compose them
inside `Sql.application_transaction`. Lifting an `IO` helper that issues its own SQL starts a
separate transaction. In a script, wrap
the work in `Sql.with_application_pool(ResultType, database, size, callback)`.
One application pool can be active per process. Use `sql(database)`
to select another database explicitly. A matching
connection string reuses the application pool, and another uses a separate connection.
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

Bind a `U32` or `Maybe<&2, U32>` directly to a PostgreSQL `bigint` parameter,
as in `to_timestamp(${from_unix}::bigint)`. TypedSQL sends `None{}` as SQL
`NULL`. Only `bigint` covers the full unsigned 32-bit range among PostgreSQL
integer types. Integer expressions without a column origin decode as
`Sql.Integer`. A parameter bound to a known column in a `Gen` application
requires that column’s type or a refinement declared in the contract.

The underlying PostgreSQL codecs also work in standalone SQL queries.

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

Import `Gen/Types.bend` to use the table records generated from the migrated build
database. For example, in a Journal controller that already imports `Sql`:

```bend
import ./Gen/Types.bend as Gen

def find_article(slug: Gen.ArticleSlug) -> IO(Sql.Outcome(Maybe<&2, Gen.Article>)):
  sql as Gen.Article """
    SELECT a.* FROM articles a WHERE a.slug = ${slug}
  """
```

The same import works in HTML views and in Bend modules without queries.
Bwf generates the module once per build that imports it. The generated source
is also available for inspection in `Gen/Types.bend`. Each table supplies a constructor in
database column order, with TypedSQL's column types and nullability. PostgreSQL
expands stars against the build schema, including in `RETURNING *`.
Use generated readers such as `Gen.Article.title(article)` in controllers and
views to access fields by name across additive migrations.

Table names are singularized and converted to PascalCase. For example,
`public.article_comments` becomes `Gen.ArticleComment` and `audit.people`
becomes `Gen.AuditPerson`. The module covers ordinary and partitioned tables
in application schemas. Bwf skips views, extension-owned tables, PostgreSQL
internal schemas and its migration ledger. Colliding model names and unsupported
column types produce build errors. The database model keeps the original SQL
labels for projection checking, including quoted column names.

For projections with a subset of columns, joins or computed fields, declare
the record that matches the result:

```bend
type Headline is Data:
  Headline{id: Gen.ArticleId, title: Gen.ArticleTitle}

def titles() -> IO(Sql.Outcome(List<&2, Headline>)):
  do IO<Sql.Outcome(List<&2, Headline>)>:
    rows <- sql as Headline """
      SELECT title, id FROM articles ORDER BY title
    """
    return rows
```

Every field must have exactly one matching SQL result label. Use a SQL alias
to rename a column or disambiguate a join. Bend checks the inferred field types,
including `Maybe` for nullable values. The SQL still determines whether the
result is a list, an optional row, or a single row. The same `as RecordName`
syntax works with `sql` inside `Sql.Session` and with `statement` blocks.

For required nested records declared in the same module as the outer record,
use quoted SQL aliases with the full field path. For example,
`u.username AS "article.author.username"` fills `ArticleView.article.author.username`.
Use Bend field names and preserve their case. Column order is unrestricted and
missing, extra, or duplicate paths are build errors. The query supplies the
joins, filters, and expressions as ordinary SQL. See the
[Journal article query](../examples/canonical/routes/article/_slug/get.bend).

A named projection can fill a `List<&2, A>` field from a one-dimensional
PostgreSQL array. A SQL NULL element fails decoding for this field type.
Use `List<&2, Maybe<&2, A>>` to preserve NULL elements. A nullable array
column still requires an outer `Maybe`. When an OpenAPI integer field is
represented by a generated type backed by `String`, the projection takes
a non-null PostgreSQL integer. The generated constructor checks its OpenAPI
constraints when decoding the row.

Optional nested records, records nested across module boundaries, and
automatic decoding of JSONB columns into OpenAPI records are outside this
projection syntax. For a left join, you can project nullable scalar fields
inside a required nested record.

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

The Journal watcher starts a private PostgreSQL instance on the first build that
needs TypedSQL or generated models. It applies the migrations once and opens a
fresh connection on each rebuild. Adding, renaming, editing or removing a
migration rebuilds the compilation database from the current migration files.
Closing the watcher removes its private cluster. The application's development
database has its own migration history and keeps its data.

Standalone `bwf check`, `build` and `serve` use a temporary instance for the
duration of the build. Both paths connect over a private local socket and use
PostgreSQL's parsed SQL function bodies to analyze
and expand the statements. This needs PostgreSQL 14 or later at build time.
Outside a SQL session, each block executes in its own transaction and verifies
its result contract before committing.

Migrations are versioned SQL files. `scripts/bwf migrate` and the development
watcher use the native Bend migration runner in `scripts/Migrate/Main.bend`.
With Bend 2.0.41 installed, `scripts/bwf-migrate [directory]` runs migrations
directly against `DATABASE_URL`. It defaults to the Journal's
migration directory. The shell launcher compiles the executable on first use.
The runner takes a transaction-scoped
advisory lock, records SHA-256 checksums, applies each file once and refuses
edits to an already applied migration. A failed migration rolls back the batch.
Migration files must not contain explicit transaction control.

### Transactions, prepared statements and pipelines

Inside `do Sql.Session<A>`, `sql` yields the inferred SQL value directly.
`Sql.transaction(A, pool, action)` checks out one connection and returns
`IO(Sql.Outcome(A))`. An unhandled failure rolls back the transaction. Use
`Sql.Session.fail(A, message)` to roll back from application code.

```bend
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

Run this action on the server’s shared pool with
`Sql.application_transaction(Sql.Integer, author_article_count())`.
Use `Sql.transaction(Sql.Integer, pool, author_article_count())` for an explicitly chosen pool.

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

```bend
def try_rename(id: Gen.ArticleId, title: Gen.ArticleTitle) -> Sql.Session<Sql.Outcome(Sql.Integer)>:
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
Run it on its own with `tests/run-bend IhpSql`. The report keeps
known gaps visible and fails on new errors. Pass `--require-parity` to also
fail on known gaps. The fixture directory records the upstream revision and
the adaptations to Bend. [IHP fixtures](../tests/fixtures/ihp_typed_sql/README.md)

## Runtime configuration

- `DATABASE_URL`: libpq connection configuration. Never commit credentials.
- `BWF_LIBPQ`: optional absolute libpq shared-library path.
- `BWF_LIBCRYPTO`: optional absolute OpenSSL 3 shared-library path.

The reference server uses port 18088. Journal smoke tests launch the same application on an available loopback port. The transport tests use port 18087.
