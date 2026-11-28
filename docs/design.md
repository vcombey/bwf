# Design adaptations from Iwf

The reference is the live Iwf checkout: seven leaf libraries, named route specs,
HTML-first views, PostgreSQL-described SQL and native libpq. This is Bend 2,
not the untyped HVM2-era Bend. The local `bend guide` and
https://github.com/bendlang/bend are the language references.

## Affine effects, reusable application code

Bend closures cannot be copied. The server and dispatch APIs therefore take
closed template handlers (`~handler`), instead of storing reusable closures in a
runtime route table. Routes contain typed encoders and decoders and are recreated
from closed definitions. `Route<A>` provides typed `match_path` and `path_to`.
Template dispatch validates the method, including GET/HEAD fallback.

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
length without its body. HTTP/1.1 text bodies only; TLS, HTTP/2, chunked bodies,
keep-alive and binary multipart uploads are not supported by this transport.
It is a development/application backend, not an Internet edge server.

## PostgreSQL and generated contracts

Each `Pg.transaction` owns a fresh libpq connection, starts a transaction, binds
parameters with PQexecParams, executes all statements, then commits or rolls
back. Blocking work runs outside Bend's event loop. Errors omit SQL parameter
values and connection strings. Configure `connect_timeout` in DATABASE_URL;
statement execution has a 10-second timeout.

A batch currently returns all result tables in memory. A fresh connection per
batch is deliberate: use PgBouncer if connection churn matters; add an internal
pool only with measurements. Application transaction batches should not contain
BEGIN/COMMIT/ROLLBACK statements; the runtime owns transaction boundaries.

The generator uses libpq PREPARE/DESCRIBE rather than parsing SQL with a regex.
Each query has generated typed parameters, a distinct result record and a strict
row decoder. Unsupported PostgreSQL OIDs stop generation. Text, booleans,
integers, decimal/float, UUIDs and timestamps have distinct result types. NULL
results require explicit `nullable` declarations because libpq describe does not
prove expression nullability. A wrong declaration fails during decoding.
This differs from Idris's elaborator macros: the generated API, not source-code
interpolation, is the public entry point. Do not hand edit generated modules.

## Sessions and authentication

Session identifiers and CSRF tokens contain 256 random bits from the OS.
The cookie contains only an opaque identifier, and PostgreSQL owns identity,
expiry and revocation. Login rotates both identifiers in one transaction.
Unsafe application routes require a session-bound CSRF token. Password hashing
uses OpenSSL scrypt (N=32768, r=8, p=1), random salts, and a full-byte comparison.
The example uses SameSite=Lax and HttpOnly; applications must enable Secure when
serving HTTPS. Rate limits, account verification, recovery and MFA are application
or edge responsibilities. Expired sessions need periodic database cleanup.

## Native ABI

Custom effects follow the installed Bend 2.0.20 runtime ABI. C code is compiled
into the executable. libpq/OpenSSL are loaded from explicitly configurable
`BWF_LIBPQ`/`BWF_LIBCRYPTO` paths or standard installation locations. Re-run the
native regression tests when upgrading Bend; its effect ABI is not stable.
