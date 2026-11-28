# Bwf — Bend Web Framework

A native, HTML-first web framework inspired by `~/iwf`, adapted to **Bend 2.0.20**.
Application controllers, routes, forms, HTML, JSON, sessions and SQL contracts are
Bend. Small native effects provide byte-safe HTTP framing, libpq and cryptography.
Python is development tooling only; it is not in the request path.

## Run

Requires Bend 2.0.20, clang, PostgreSQL, libpq and OpenSSL 3. The installed Bend
compiler targets native C for this framework. The pure libraries also run on the
JavaScript target; native effects deliberately reject that target.

Use a **dedicated development database**:

```sh
export DATABASE_URL='host=127.0.0.1 port=5432 dbname=bwf connect_timeout=3'
scripts/bwf migrate
scripts/bwf generate
scripts/bwf serve
# http://127.0.0.1:18088
```

The example binds loopback and sets development cookies without `Secure`.
Production applications must use secure cookies behind HTTPS. Never run the
example migrations against an existing application database.

The database used during development in this checkout is isolated under `.bwf/`.
No Iwf or Elron database is used. See [local development](docs/development.md).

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

The framework layer in `src/Bwf/` adds typed bidirectional routes, controllers'
HTTP server, typed form errors, cookies, server-side sessions, CSRF and scrypt
password authentication. The reference application adds database-generated query
contracts, registration, session rotation, article CRUD with ownership checks,
JSON endpoints and OpenAPI documentation.

## Example

```python
import Base
import ./libs/http/Http.bend as Http
import ./libs/html/Html.bend as Html
import ./src/Bwf/Server.bend as Server

def hello(request: Http.Request) -> IO(Http.Response):
  IO.pure(Http.Response, Http.html(200,
    Html.render(Html.page("Hello", [Html.Element{"h1", [], [Html.Text{"Hello, Bend!"}]}]))))

def main() -> IO(Unit):
  Server.serve(~hello, "127.0.0.1", 8080)
```

`~hello` is a closed Bend template, so the server can reuse the handler without
copying an affine closure. Every socket is transferred to exactly one request
handler and closed after its response.

## Verify

```sh
scripts/bwf check
scripts/bwf build
scripts/bwf test  # requires DATABASE_URL and the migrated example schema
```

See [design](docs/design.md), [development](docs/development.md) and
[porting coverage](docs/porting.md) for precise boundaries and tradeoffs.
