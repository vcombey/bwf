# Bwf — Bend Web Framework

An HTML-first web framework inspired by `~/iwf`, adapted to **Bend 2.0.20**.
Application controllers, routes, forms, HTML, JSON, sessions and SQL contracts compile to
Bend. The Journal imports its OpenAPI 3.1 contract for URL templates, controller signatures and typed responses. Small native effects provide byte-safe HTTP framing, libpq and cryptography.

## Create an application

Install Node.js 20 or later, npm, Bun, Clang and the libyaml development
headers. Bwf downloads its pinned Bend 2.0.40 toolchain on first use and
reports which tools it is compiling.

```sh
git clone https://github.com/vcombey/bwf.git
cd bwf
npm ci
./scripts/bwf new ../my-site
cd ../my-site
../bwf/scripts/bwf dev
# http://127.0.0.1:18088
```

Edit `View/Home.bsx` to update the page. The starter includes an OpenAPI
route, a Bend controller, a BSX view and public assets. Run
`../bwf/scripts/bwf check` to check it, or `../bwf/scripts/bwf static` to
export it to `build/site`.

The starter runs without a PostgreSQL server. To add a database, install
the PostgreSQL server tools and libpq, add a SQL migration in `Migrations/`
and restart `dev`. Use `BWF_DEV_DATABASE=1` to start a local database before
adding your first migration.

To run `bwf` by name, run `scripts/install-cli` from the framework checkout.
It links the launcher into `~/.local/bin` or another bin directory you pass
as an argument. Keep the framework checkout available.

## Run the Journal example

Development runs the Journal as JavaScript on Bun. Install Bun, clang, PostgreSQL,
libpq and OpenSSL 3. Bwf installs the pinned Bend 2.0.40 compiler locally on the
first use. `scripts/bwf check` uses that toolchain. The legacy reference
test suite uses a separate Bend 2.0.20 executable on PATH.

The `scripts/bwf` launcher runs the Bend CLI. Its compiler handles BSX, TypedSQL,
database models and OpenAPI contracts. The development tools manage assets,
recompilation, PostgreSQL, migrations and framework packaging. YAML imports require libyaml and its headers.
The reference application also uses Node.js 20 or later and npm to build its
Tailwind stylesheet and prepare its Markdown assets. Install the locked dependencies, then start the application and its
dedicated local PostgreSQL database.

```sh
npm ci
scripts/bwf install-compiler
scripts/bwf dev
# http://127.0.0.1:18088
```

The command initializes `.bwf/postgres` on first use, applies migrations and builds
the server. Leave it running while editing. Changing a BSX view, including a text label,
recompiles the application and restarts Bun. Controller and SQL edits follow
the same path. The watcher keeps the checked Base and Bwf declarations in memory and
checks every application declaration after each edit. A change to the framework
refreshes its cache. Use `scripts/bwf dev --target native` for native development.
Measure view and controller saves with `tests/run-bend DevReload --controller`.
Add `--target native` to benchmark the native executable.
`Ctrl+C` stops the web server and leaves PostgreSQL running for the
next launch. To select a PostgreSQL installation, set `BWF_PG_BIN` to its `bin`
directory. For a separate **dedicated development database**, use:

```sh
export DATABASE_URL='host=127.0.0.1 port=5432 dbname=bwf connect_timeout=3'
scripts/bwf-migrate
scripts/bwf serve
# http://127.0.0.1:18088
```

The example binds loopback and sets development cookies without `Secure`.
Production applications must use secure cookies behind HTTPS. Never run the
example migrations against an existing application database.

The database used during development in this checkout is isolated under `.bwf/`.
No Iwf or Elron database is used. See [local development](docs/development.md).

## Bwf developer guide

Read the [Bwf guide on GitHub Pages](https://vcombey.github.io/bwf/guide/).

Start the guide from the repository root.

```sh
scripts/bwf guide
```

Open the [Bwf guide](http://127.0.0.1:18089/guide) and select **Français** in the header to switch languages. Start with **Build the Journal** for the eight-step tutorial or use the chapter navigation to look up a feature. The guide runs without a database and uses the same Bwf server as the [landing page](http://127.0.0.1:18089).

## Export a static site

```sh
npm ci
scripts/bwf static --base-path /bwf
```

The command uses Bun to export the landing page, both languages of the guide and their
assets to `build/site`. The output can be uploaded to GitHub Pages as a static
site. Use `--base-path /bwf` for a project site mounted at `/bwf/` and omit it
for a site hosted at the domain root. Search runs in the browser in the static
edition. Use `--target native` for a native renderer. See [static entry points](docs/development.md#static-entry-points)
to export the public routes of another Bwf application.

## Journal demo

Journal implements the [RealWorld browser journeys](https://docs.realworld.show/specifications/frontend/routing/)
as server-rendered BSX pages. The home page has a paginated global feed, a feed
for followed authors and tag filtering. Readers can register, sign in, edit
their profile, change their password and sign out. Profiles show published and
favorited articles. Signed-in readers can follow profiles, favorite articles
and comment. Authors can publish and edit articles or delete their own articles
and comments.

The pages use Bwf's cookie sessions and CSRF-protected HTML forms. The article
page renders sanitized Markdown in the browser. The navigation uses
[typed MessageFormat 2 translations](docs/translations.md).
After starting the Journal,
open [Swagger UI](http://127.0.0.1:18088/docs) to explore its OpenAPI contract and
try `GET /healthz`. See [how to add Swagger UI to your app](docs/development.md#serve-swagger-ui).

## Libraries

| Iwf library | Bend module | Responsibility |
| --- | --- | --- |
| idris-http | `libs/http/Http.bend`, `Text.bend`, `Transport.bend` | Protocol values, UTF-8 URLs, bounded native transport |
| idris-html | `libs/html/Html.bend` | Escaped HTML tree and direct elements |
| json | `libs/json/Json.bend` | Total JSON lexer/parser, Unicode, lossless numeric literals |
| idris-sql | `libs/sql/Sql.bend` | Parameterized SQL, scalar types, row decoders |
| idris-postgres-runtime | `libs/postgres_runtime/Postgres.bend` | libpq transactions on worker threads |
| idris-schema | `libs/schema/Schema.bend` | JSON Schema builders |
| idris-openapi | `libs/openapi/OpenApi.bend` | OpenAPI 3.1 from route metadata and schemas |

The framework layer in `src/Bwf/` adds typed bidirectional routes, controller
bindings for sessions and typed forms, CSRF checks and password authentication.
The reference application uses database-generated query contracts in its controllers
and application queries.

## Example

Place this entry point in a `.bsx` file and compile it with
`scripts/bwf build --entry <file.bsx>`.

```text
import Base
import ./libs/http/Text.bend as Text
import ./libs/http/Http.bend as Http
import ./libs/html/Html.bend as Html
import ./src/Bwf/Server.bend as Server

def welcome() -> Html.Html:
  <h1>Hello, Bend!</h1>

def hello(request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    return Http.html(200, Html.render(welcome()))

def main() -> IO(Unit):
  Server.serve(~hello, "127.0.0.1", 8080)
```

`~hello` is a closed Bend template, so the server can reuse the handler without
copying an affine closure. Every socket is transferred to exactly one request
handler and closed after its response.

## BSX views

Use a `.bsx` module to write HTML directly inside Bend functions. Import the HTML
module as `Html` and the HTTP text module as `Text`, then import the view with its
`.bsx` extension. Bwf lowers the markup before calling Bend in `dev`, `check`,
`build` and `serve`.

```text
def article_link(title: String, url: String) -> Html.Html:
  <article class="card">
    <h2>{title}</h2>
    <a href={url}>Lire l’article</a>
  </article>
```

Use `{expression}` for a Bend string in text or attribute values. The HTML
renderer escapes it. In children, the same syntax inserts `Html.Html` values
when their types are known from function signatures or simple local bindings.
For more complex HTML expressions, `{@expression}` selects an HTML child
explicitly. Use `<>...</>` to group several siblings.
See the [Journal views](examples/canonical/View/) for forms and page
contents written in BSX. The router applies the
[default layout](examples/canonical/View/Layout.bsx) automatically to pages
returned by `Controller.render(view)`. Put a top-level `<head>` in your view to
set the page’s `<title>` or add metadata and assets to the layout’s head.
Use a single `<html>` root to render a standalone document through the same
controller. See [standalone pages](docs/controller.md#rendre-une-page-autonome).

## HTMX

Add `{Htmx.assets()}` to your BSX layout to load the bundled client. The Journal uses ordinary links and forms with `hx-boost` for pagination and favorites. Operations marked `x-bwf-htmx: true` can return a typed HTML fragment. See the [controller guide](docs/controller.md#servir-une-page-et-un-fragment-avec-htmx).

## Auto Refresh

Auto Refresh watches the PostgreSQL tables explicitly selected by each page or HTMX fragment and pushes changed HTML over one shared WebSocket per tab. The Journal keeps article pages and paginated feeds live across independent browser sessions. See [Auto Refresh](docs/auto-refresh.md) for controller-declared tables, typed change batches, database triggers and browser tests.

## Static files

Put public files in the root `static/` directory. Bwf serves them directly
under `/static/`, before controller routing and session handling. In a BSX
view, import `libs/http/Static.bend` as `Static` and use the asset helper.

```html
<link rel="stylesheet" href={Static.asset_path("app.css")} />
<img src={Static.asset_path("images/logo.png")} alt="Logo" />
```

Use `static/` for plain CSS, JavaScript, images, and fonts. The Journal's
Tailwind entry point lives in `tailwind/app.css`. The Bwf CLI compiles it to
`static/app.css` and scans the BSX views referenced by its `@source` directive.
Run the native executable from the project root so it can find `static/`.
[Journal Tailwind source](tailwind/app.css) ·
[IHP static assets](https://ihp.digitallyinduced.com/Guide/assets.html)

## Typed SQL

Write SQL directly in a Bend controller using an unannotated binding in a
`do` block. The Journal shares a PostgreSQL connection pool across its controllers and helpers. Bwf binds
`${expression}` as a PostgreSQL parameter.

```text
article <- sql """
  SELECT title, body
  FROM articles
  WHERE id = ${article_id}
"""
```

Bwf describes the query against the project migrations before Bend checks the
parameters and the result. This example returns a `Result` containing
`Maybe<&2, Sql.Pair(String, String)>`. On success, `None{}` means the article
is absent and `Some{(title, body)}` contains its fields. The query and
decoder are generated during the build. See the [show controller](examples/canonical/Controller/Articles/Show.bend)
and the [development guide](docs/development.md#sql-contracts).

Use `SELECT *`, `SELECT alias.*` or `RETURNING *` to select every column.
PostgreSQL expands the projection at build time. The compiled query keeps
its explicit column list when a migration adds columns later.

Use a `do Sql.Session<A>` block and `Sql.application_transaction(A, action)` to
compose multiple typed queries in one transaction on the application's pool. The
[development guide](docs/development.md#transactions-prepared-statements-and-pipelines)
covers reusable statements, connection pools, pipelines and cancellation.

## Verify

```sh
scripts/bwf check
scripts/bwf build
scripts/bwf test  # requires DATABASE_URL and the migrated example schema
```

See the [controller walkthrough](docs/controller.md) for the Journal's request
lifecycle and the available route bindings.

See [design](docs/design.md), [development](docs/development.md) and
[porting coverage](docs/porting.md) for precise boundaries and tradeoffs.

## License

Bwf's original code is licensed under the [MIT License](LICENSE).
