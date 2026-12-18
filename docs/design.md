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

Bend's `TCP.listen` and `TCP.accept` serve both targets. Each connection runs
in its own task. HTTP/1.1 application responses keep the connection open for
up to 256 requests unless either side asks to close it. Pipelined requests
are processed in order. A failed read or write ends the connection. Each
request gets a fresh log ID. HEAD reports the representation length without
sending its body.

The shared C receive effect waits for socket readiness on Bend's event loop.
It reads exactly one request, leaving any subsequent bytes in the socket.
Both native and Bun builds bundle [llhttp 9.5.0](https://github.com/nodejs/llhttp/tree/ef74aca5c673d6f682214a63ec9f5d23aff977f4).
It parses the request line and headers once. Bend receives the original method,
the request target, ordered header pairs and the body. `Http.request_target`
validates the path and decodes the query. `Http.parse` remains available for
requests already held in memory, including Auto Refresh replays.

For a [custom method](openapi-compatibility.md#http-query) outside llhttp's HTTP
method list, the adapter validates the method token and supplies a known verb
to the parser. The router and logs retain the original spelling. The same
target, header and body checks apply to every method.

Bend embeds one C file per effect in the generated program. The prefix of
[`receive.c`](../libs/http/effs/receive.c) contains the parser and its MIT
license. To refresh it, point [`scripts/vendor-llhttp`](../scripts/vendor-llhttp)
at a local llhttp checkout containing the pinned revision. The script keeps
the BWF adapter after the `End of vendored llhttp` marker intact. Application
builds use the bundled code directly.

The 10-second deadline covers the entire read, including the idle wait.
An idle connection closes silently. An incomplete request times out with
408. Headers are limited to 16 KiB and the server allows a 1 MiB body.
Requests require one Host and allow at most one Content-Length. The reader
rejects Transfer-Encoding and validates UTF-8 after assembling the bytes.

Static files under `/static/` bypass routing and session loading. Their
binary responses close the connection. WebSocket upgrades hand the socket
to Auto Refresh. TLS, HTTP/2, HTTP/3, chunked bodies and binary multipart
uploads remain outside this application server's transport.

### Reverse proxy

BWF starts on its own. For public deployments we recommend a reverse proxy
such as Nginx or Caddy. Let the proxy handle TLS and the public HTTP protocols,
and forward HTTP/1.1 to BWF. Preserve the Host header and enable WebSocket
upgrades for Auto Refresh. Configure upstream idle timeouts below 10 seconds.

The optional [Caddyfile](../examples/Caddyfile) serves HTTPS, HTTP/2 and
HTTP/3 in front of BWF. Set `BWF_PUBLIC_ORIGIN` to the public HTTPS origin
in both processes and `BWF_PORT` to the loopback port (default 18088).
Run `caddy run --config examples/Caddyfile` on the application host.
HTTP/3 requires UDP on the public HTTPS port in addition to TCP. The
[upstream keepalive](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy#the-http-transport)
is five seconds to retire idle sockets before BWF closes them. Clients
still need to send a known body length for uploads.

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

For writes, `bwf check` rejects a known nullable expression assigned to a
validated `NOT NULL` column. For example, given `name: Maybe<&2, Gen.Username>`,
`UPDATE users SET username = ${name}` fails during the build. To keep the
current name when the parameter is absent, use
`UPDATE users SET username = COALESCE(${name}, username)`.

The check follows casts, `NULLIF`, the result branches of `CASE` (including
an omitted `ELSE`), multi-row `VALUES`, simple projections and nonrecursive
CTEs. An outer join can introduce nulls even for a required source column.
A direct `WHERE column IS NOT NULL` guard narrows that column, including
inside an `AND`. The analysis does not prove arbitrary predicates. It leaves
unknown results such as custom functions and set operations to PostgreSQL.
The database still enforces the constraint on every write.

PostgreSQL deparses the statement with projections expanded. The compiler
describes that SQL again with the original parameter OIDs and checks the result
contract before embedding it in the executable.

The inline runtime passes the described parameter OIDs to libpq and checks
result labels, OIDs, nullability and row count before commit. The Journal's
controllers hold the home, profile and article queries. The views use records
generated from the OpenAPI contract.

### Column identity and value domains

TypedSQL tracks the identities of primary and foreign keys. With a shared
OpenAPI model it also tracks the nominal types of bound columns. For example,
a join on `articles.author_id = users.id` can use the same user identity.
Comparing `articles.id` with `users.id` fails during the build even if both
columns use UUIDs. The check follows projections, conditional alternatives
and direct assignments. An arbitrary SQL function can erase the provenance
of a value. PostgreSQL remains authoritative for constraints and triggers.

For shared columns the generator reads the labels of PostgreSQL enums and
recognizes validated single-column checks for integer intervals, text length,
nonblank text after trimming spaces, and supported conjunctions. It ignores
unsupported expressions, multi-column predicates and unvalidated checks.
After a migration, regenerate the types and recompile the application.
An unknown label fails decoding when an older application reads it.

Use `Sql.make_id("users", text)` for a UUID from an external source and
`Sql.id_value("users", id)` when serializing it. The UUID syntax proof
does not establish that the row exists. `Sql.uuid_cell` checks unbound UUIDs.
`Sql.bytes_cell` checks hex pairs and `Sql.json_parameter` returns a fallible
`Sql.JsonText`. The UUID, identity, byte and JSON wrappers now carry proofs.
Update old constructor patterns to accept the extra erased field.

Integer decoders check signed 16-, 32- and 64-bit bounds. Numeric decoders
keep the decimal spelling and accept PostgreSQL special values. Date,
timestamp and timestamptz decode separately into `Sql.Date`,
`Sql.LocalTimestamp` and `Sql.Timestamp`. Use ISO date output. The decoders
also accept infinity. These scalar checks run on incoming values. A manually
constructed numeric or temporal wrapper still needs validation. PostgreSQL
enforces numeric precision, scale and the full calendar range.

### Transactions and diagnostics

For a generated mutation, BWF runs the Bend decoder before commit. This
includes a modifying CTE with an outer SELECT. If the decoder fails, the
transaction rolls back. An explicit `sql(db)` mutation opens a one-connection
pool for that call. Prefer the application pool or an explicit session for
repeated operations. A read invoking a function with hidden side effects
cannot be identified reliably. Use a session when atomic decoding matters
there. Raw `Sql.query` has no Bend projection to check.

`Sql.classified(R, result)` converts an existing `Sql.Outcome(R)` to a
result with `Sql.DatabaseError`. The driver preserves allowlisted SQLSTATEs
for unique, foreign key, check, exclusion and not-null violations, serialization
failures, deadlocks and cancellation, including failures at commit. It discards
server-provided messages. Some result mismatches and connection failures have
their own categories. Unrecognized errors become `Sql.OtherError`. This
adapter classifies exact strings for compatibility. Custom error strings
can share these labels. Treat the detail as private and decide explicitly
whether an operation is safe to retry.

## Sessions and authentication

Session identifiers and CSRF tokens contain 256 random bits from the OS.
The cookie contains only an opaque identifier, and PostgreSQL owns identity,
expiry and revocation. Login rotates both identifiers in one transaction.
Browser form bindings require a session-bound CSRF token. During page rendering,
Bwf inserts the token into internal POST forms when a session is available.
A protected form with a valid token and an anonymous session redirects to the
configured login path.
Session creation and login take distinct `Session.Token` and `Session.CsrfToken`
values. Loading checks for nonempty cookie-safe text. A single validated UUID
foreign key on `bwf_sessions.user_id` supplies the table for `Session.UserId`.
Without a unique target the session keeps the string fallback.

Use `Auth.hash_password(Auth.Password{secret})` to obtain a checked
`Auth.PasswordHash`. Store `Auth.encoded(hash)` and pass a stored value through
`Auth.decode_hash` before verification. `Auth.verify_stored` rejects malformed
verifiers. The existing `Auth.hash` and `Auth.verify` string adapters remain.
Password hashing uses OpenSSL scrypt (N=32768, r=8, p=1), random salts, and a full-byte comparison.
The example uses SameSite=Lax and HttpOnly; applications must enable Secure when
serving HTTPS. Rate limits, account verification, recovery and MFA are application
or edge responsibilities. Expired sessions need periodic database cleanup.

## Verifying the generated boundaries

For projects with a database, the CLI stages SQL, session and dependent
modules together. This keeps generated queries and application code on one
set of nominal types. It also checks numeric JSON leaves before passing a
tree to the pinned serializer. Direct imports of the published 0.1.2.0
package outside that build still use the published code. Regenerate and
recompile before using the constructors described here.

Run `tests/run-bend TypedSqlChecks` for source diagnostics, including
nullable writes, and `python3 tests/shared_types.py` for column identities.
The scripts `tests/column_domains.py`, `tests/session_identity.py` and
`tests/response_formats.py` exercise generated projects. The framework test
driver runs `TypedSqlAtomic` on JS and native to check rollback, SQLSTATE,
invalid stored values and round trips through the session decoder.

## Native ABI

Custom effects follow the runtime ABI of the Bend release pinned by Bwf. C code is compiled
into the executable. libpq/OpenSSL are loaded from explicitly configurable
`BWF_LIBPQ`/`BWF_LIBCRYPTO` paths or standard installation locations. Re-run the
native regression tests when upgrading Bend; its effect ABI is not stable.
