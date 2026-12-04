# Design adaptations from Iwf

The reference is the live Iwf checkout: seven leaf libraries, named route specs,
HTML-first views, PostgreSQL-described SQL and native libpq. This is Bend 2,
not the untyped HVM2-era Bend. The local `bend guide` and
https://github.com/bendlang/bend are the language references.

## Affine effects, reusable application code

Bend closures are affine. The server and router therefore take closed template
handlers (`~handler`). The application recreates its list of bound endpoints for
each request. Routes contain typed encoders and decoders, and `Route<A>` provides
typed `match_path` and `path_to`. The router selects a path and method before
applying the chosen endpoint's session or form policy. GET supplies HEAD when
the same path has no explicit HEAD binding.

The compiler requires structural recursion and rejects matching a computed
value directly. Parsers use explicit states; JSON uses a stack. Native effects
and the server's explicitly `@unsafe` accept loop are outside proof guarantees.
A successful type check is not a proof of HTTP, SQL or authentication correctness.

## HTML and JSON

Views construct direct HTML elements. Text and attributes are escaped;
`Trusted` is an explicit escape hatch for static trusted markup. Tag/attribute
names are developer-owned. The library does not sanitize arbitrary HTML, CSS or
URL schemes. Use `Text` for untrusted text, never `Trusted`.

JSON numbers retain their original decimal/exponent representation to avoid
floating-point precision loss. Rendering is bounded by 100,000 work items and
returns an error on exhaustion. The parser rejects invalid number syntax,
trailing commas and unpaired Unicode surrogates. It preserves object property
order. Applications must not construct `Number` with unvalidated raw text.

## HTTP runtime

The native receive effect accumulates bytes before decoding UTF-8. It enforces a
16 KiB header limit, configurable body limit (1 MiB in the server), an absolute
10-second receive deadline, one Host header, one Content-Length, and no
Transfer-Encoding. The server handles one request per connection, emits
Connection: close, and runs requests concurrently. HEAD emits the representation
length without its body. Controller bodies are UTF-8 text. The native server
streams files under `/static/` as bytes before routing or loading a session.
TLS, HTTP/2, chunked bodies,
keep-alive and binary multipart uploads are not supported by this transport.
It is a development/application backend, not an Internet edge server.

## PostgreSQL and generated contracts

Each `Pg.transaction` owns a fresh libpq connection, starts a transaction, binds
parameters with PQexecParams, executes all statements, then commits or rolls
back. Blocking work runs outside Bend's event loop. Errors omit SQL parameter
values and connection strings. Configure `connect_timeout` in DATABASE_URL;
statement execution has a 10-second timeout.

A batch returns all result tables in memory. TypedSQL also accepts an explicit
bounded pool. A `Sql.Session` owns one transaction while its typed statements
run and decode. Pipelines schedule independent statements on that connection
before receiving results. Nested sessions create uniquely named savepoints
on the leased connection. Only the outer session can commit the transaction.
The runtime owns transaction boundaries in both APIs.

Inline SQL is lowered to a private Bend module during the build. PostgreSQL
validates the statement and describes the parameter and result types. Bend checks
the interpolated expressions against the generated parameter types. The
compiler inspects PostgreSQL's analyzed query tree and catalog constraints for
nullability and cardinality. Unknown row-producing shapes use lists and nullable
fields. Unsupported PostgreSQL OIDs stop generation.

PostgreSQL deparses the statement with projections expanded. The compiler
describes that SQL again with the original parameter OIDs and checks the result
contract before embedding it in the executable.

The inline runtime passes the described parameter OIDs to libpq and checks
result labels, OIDs, nullability and row count before commit. The Journal's
controllers hold the home, profile and article queries. The views use records
generated from the OpenAPI contract.

## Sessions and authentication

Session identifiers and CSRF tokens contain 256 random bits from the OS.
The cookie contains only an opaque identifier, and PostgreSQL owns identity,
expiry and revocation. Login rotates both identifiers in one transaction.
Browser form bindings require a session-bound CSRF token. During page rendering,
Bwf inserts the token into internal POST forms when a session is available.
A protected form with a valid token and an anonymous session redirects to the
configured login path.
Password hashing
uses OpenSSL scrypt (N=32768, r=8, p=1), random salts, and a full-byte comparison.
The example uses SameSite=Lax and HttpOnly; applications must enable Secure when
serving HTTPS. Rate limits, account verification, recovery and MFA are application
or edge responsibilities. Expired sessions need periodic database cleanup.

## Native ABI

Custom effects follow the runtime ABI of the Bend release pinned by Bwf. C code is compiled
into the executable. libpq/OpenSSL are loaded from explicitly configurable
`BWF_LIBPQ`/`BWF_LIBCRYPTO` paths or standard installation locations. Re-run the
native regression tests when upgrading Bend; its effect ABI is not stable.
