# Installing and using BWF

## Install a release

On macOS and Linux (ARM64 or x86_64), install the launcher with Homebrew.
The first invocation downloads and verifies the runtime for your platform.

```sh
brew install vcombey/tap/bwf
bwf --version
```

Without Homebrew, download the installer from the
[CLI release](https://github.com/vcombey/bwf/releases/tag/cli-v0.1.13.0)
into a fresh directory. Review it before running it.

```sh
curl -fL https://github.com/vcombey/bwf/releases/download/cli-v0.1.13.0/install -o install
less install
sh install 0.1.13.0
export PATH="$HOME/.local/bin:$PATH"
bwf --version
```

## Build a local installation

On macOS or Linux, install Python 3, Node.js 22.12+ with npm, Bun 1.4.1,
Clang, libyaml and its development headers, curl and tar. On macOS use the
Homebrew libyaml package. From a BWF checkout run:

```sh
./scripts/setup
export PATH="$HOME/.local/bin:$PATH"
bwf --version
```

The setup script builds a platform archive and verifies its SHA-256 before
installing it. For a clean dependency tree, run `npm ci` before packaging.
The executable in `~/.local/bin` points to an installation under
`~/.bwf/versions`. It works independently of the source checkout. Set
`BWF_HOME` and `BWF_BIN` to use different directories. The installer refuses
to overwrite unrelated commands. The contributor helper `scripts/install-cli`
still links directly to a checkout for testing changes to BWF itself.

## Start a site

```sh
bwf new my-site
cd my-site
bwf doctor
bwf dev
```

The bundle includes Bun, Bend, libyaml, browser assets, the published BWF
library and precompiled development tools. The first page uses no PostgreSQL.
Run `bwf check`, `bwf test`, `bwf build --target js` or `bwf static` without
installing project dependencies. Native compilation (`bwf build` by default)
also requires a system C toolchain. PostgreSQL tools are needed for migrations.
Set `BWF_OFFLINE=1` to disable release downloads and point BendHub resolution
at an unavailable local address. User code and additional external packages
can have their own network requirements.

From the project root or any descendant, `bwf dev` starts at 127.0.0.1:18088,
then tries the next port on an address conflict. The watcher keeps the socket
when the application restarts. `--port 9000` takes priority over `BWF_PORT`.
Either setting requires that exact port. On a terminal, follow the displayed
URL. Use `--verbose` for compiler details and `--json` for server events.
Redirected stdout remains JSON Lines. Diagnostics go to stderr.

The managed session applies to the normal application entry point. The
starter explicitly reads BWF_PORT and calls the server with 127.0.0.1.
Custom entries launched with `--entry` run once and control their own listener.
A native build can run directly from the project root with
`BWF_PORT=8080 ./build/app`. Keep the static directory beside the application.

## Format Bend files

Run `bwf fmt` anywhere in a project to format its `.bend` files in place.
Pass files or directories relative to the current directory to narrow the scope.

```sh
bwf fmt routes main.bend
bwf fmt --check
```

`--check` prints files that would change and leaves them untouched. It exits
with 0 for clean files, 1 for differences and 2 for formatting errors. Directory
walks skip hidden entries, symlinks, `Gen`, `generated`, `build`, `dist`, `vendor`
and `node_modules`. A formatting error stops the batch before any writes.

BWF uses [Bend’s formatter](https://github.com/bendlang/bend/tree/1ecc06bef25b00675a275423b7a2ba26e7275a46/tools/bend-fmt-lsp)
for indentation and spacing, Prettier for inline HTML, and
[prettier-plugin-sql-cst](https://github.com/nene/prettier-plugin-sql-cst)
for PostgreSQL in `sql` and `statement` blocks. With `sqlWrap: "collapse"`,
short queries fit on one line. Longer queries wrap at a target width of 100
columns, including indentation and Bend expressions. The plugin's PostgreSQL
parser is experimental. BWF checks SQL tokens and compares PostgreSQL parse
trees locally before writing. HTML text and embedded expressions are preserved.
No database connection is needed. Standalone SQL migrations are left alone.

## Versions and existing projects

Commit `.bwf-project` alongside the sources. Its exact four-part version selects the tools
for ordinary commands. A missing version is fetched from its CLI release.
A global update leaves project pins unchanged.

| Command | Result |
| --- | --- |
| `bwf doctor` | Check the selected installation and database requirements |
| `bwf migrate-project` | Preview legacy starter imports and the version pin |
| `bwf migrate-project --apply` | Apply the previewed import and marker changes |
| `bwf upgrade` | Preview the latest CLI release if it belongs to the same major and minor series |
| `bwf upgrade 0.1.13.0 --apply` | Install that version if missing and update project imports and pin |
| `bwf self-update` | Install the latest released launcher for a script installation |

CLI versions 0.1.3.0 through 0.1.13.0 use the published `bend-web-framework@0.1.2.0` library.

Version 0.1.13.0 generates standalone Bend models and JSON codecs directly
from `components.schemas`. Remove the top-level model list and run `bwf check`.
Previously unused schemas now have to compile. Fix invalid references and
unsupported schemas or remove obsolete definitions.

Version 0.1.12.0 infers HTML layout handling, form errors, live validation,
success formats and shared 404/500 responses. [Review the inferred contracts](openapi-compatibility.md)
and update controllers that select a status by format. UUIDs, IPv4 addresses,
emails, dates, times and timestamps are now validated automatically.

To keep MCP enabled, add [`mcp.bend`](../examples/canonical/mcp.bend)
beside the OpenAPI document and list the tools explicitly. Without this file
the generated router does not mount `POST /mcp`.

Version 0.1.11.0 removes two OpenAPI extensions. Before upgrading, replace
`x-bwf-access` with [OpenAPI cookie security](openapi-compatibility.md)
and keep the appropriate controller context. Remove `x-bwf-response-type`
and rename each response and its constructors after the operation ID.
For example, `operationId: home` generates `Gen.HomeResponse` and
`Gen.Home200`. Operations can still share response schemas. Run `bwf check`
after migrating your controllers.

Version 0.1.10.2 keeps an HTMX fragment with a stable id and `hx-preserve`
intact when Auto Refresh updates its parent. Journal uses this to keep a
comment draft while other readers post. The settings form now shows username
and email conflicts on the affected fields, with HTTP 422 on submission.

Version 0.1.10.1 checks nullable writes and column identities during compilation.
TypedSQL decodes mutations before commit. When upgrading, run `bwf check`
and review [SQL constructors and session types](design.md#column-identity-and-value-domains).
The [OpenAPI format checks and response status restrictions](openapi-compatibility.md#opt-in-checks)
are opt-in.

Version 0.1.9.0 lets a GET action take typed form parameters. For HTML
previews and rejected submissions, BWF runs the GET again with the submitted
form state. JSON validation and accepted submissions skip this step.
See [form validation](form-validation.md#choix-de-la-vue-html).

Version 0.1.8.0 gives each database column its own Bend type. When upgrading,
check SQL parameters and form values against the [generated column types](development.md#sharing-a-column-type).
Use the same type for a foreign key and its referenced column.

Version 0.1.7.0 moves `Gen.bend` to `Gen/Types.bend`. Run `bwf upgrade` to preview
the import changes. With `--apply`, BWF preserves aliases, removes the old
generated file and updates its ignore rule. Run `bwf check` to generate the modules.
Version 0.1.6.0 checks `url()` in redirects as well as links and form actions.
Before upgrading, replace generated `target_*`, `path_*` and `url_*` calls with
the OpenAPI path template, for example `Contract.To{url("/article/{slug}")}`.
Version 0.1.5.0 generates a single `Gen.bend` for OpenAPI and database types.
Version 0.1.4.0 supports `U32` and optional `U32` parameters for PostgreSQL `bigint`.
Update the launcher before upgrading a project. If an older launcher wrote
`@0.1.3.0` imports, run `bwf upgrade 0.1.13.0 --apply` with the new launcher
to align them.

## Local databases and fixtures

Place an optional `Fixtures.sql` beside `main.bend`. Write PostgreSQL statements
without transaction control or psql commands. On first creation, `bwf dev`
runs migrations and fixtures in one transaction. Later edits produce a hint.
Restarting keeps the current data, including an intentionally empty database.

| Command | Effect |
| --- | --- |
| `bwf db check` | Validate migrations and fixtures in a disposable cluster. |
| `bwf db console` | Open psql on the project’s development database. |
| `bwf db reset` | **Replace all local rows** after preparing a new database. |
| `bwf db reset --no-fixtures` | Replace local data using migrations alone. |
| `bwf db dump` | **Replace Fixtures.sql** after testing the export in isolation. |

These commands ignore `DATABASE_URL`. Close other psql connections before a
reset. The development server reconnects on its original port. A failed
migration or fixture import leaves the old database in place.

With database migrations, `bwf test` uses a fresh database per invocation,
shared by its tests. `bwf check`, `bwf build` and `bwf migrate` skip fixtures.

Only dump sample data. The export contains application values including any
personal data and password hashes. BWF skips sessions, migration history and
runtime tables. Exclude additional tables in `.bwf-project` before exporting.

```ini
fixtures.exclude=api_keys,oauth_tokens,private.audit_log
```

The export targets small datasets. It orders tables by foreign keys, preserves
owned sequences and rejects cycles between tables. Keep a hand-written file
for custom transformations or cyclic dependencies. Review the diff before
committing it.

## Migrate an existing site

Back up the application or commit your changes first. In the directory
containing `.bwf-project`, inspect the preview before applying it.

```sh
bwf migrate-project
bwf migrate-project --apply
bwf check
bwf dev
```

The migration updates the project marker and recognized starter imports.
It preserves your local aliases. The examples below use the aliases from
a new site with BWF 0.1.13.0.

| File | Current syntax |
| --- | --- |
| Main module | `import ./Gen/Routes.bend as GenRoutes` |
| Home route | `import ../Gen/Types.bend as Gen` |
| Controller dependency | `import bend-web-framework@0.1.2.0/Controller.bend as Controller` |
| HTMX assets in the layout | `{@Htmx.assets()}` |

BWF generates the modules in `Gen/` from the contract, routes and migrated database.
Add `/Gen/` to `.gitignore`. A regular interpolation such as `{title}` escapes
text. Use `{@Htmx.assets()}` for the HTML returned by the framework.

### Explicit startup

The migration keeps custom startup code. To adopt the current starter's
typed environment helpers, copy [Env.bend](../templates/application/Env.bend)
beside `main.bend`, import it with `import ./Env.bend as Env`, and keep your
own handler and configuration. The [starter](../templates/application/main.bend)
uses these definitions.

```bend
def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  GenRoutes.dispatch(config, request)

def main() -> IO(Unit):
  do IO<Unit>:
    port : U32 <- Env.port("BWF_PORT", 18088)
    config : Controller.Config = Controller.Config{"", "/", False{}}
    Server.serve_with(~Controller.Config, ~app, config, "127.0.0.1", port)
```

`Env.port` uses the default when the variable is absent and rejects values
outside 1–65535. `Env.bool` accepts true, false, 1 and 0. `Env.string` takes
a default and `Env.required` rejects missing or empty values.

Existing sites can add [the starter layout test](../templates/application/tests/main.bend)
as `tests/main.bend` and run `bwf test`. The migration leaves the site's
README, test suite and database alone. Use `bwf migrate` for SQL migrations.

## Distributing a release

The CLI workflow builds macOS and Linux archives on ARM64 and x86_64.
A manual workflow run tests and uploads artifacts only. A matching
`cli-vX.Y.Z.W` tag also publishes the archives, checksums, launcher binaries,
installer and generated Homebrew formula to a GitHub release after all four
platforms pass. Publish the generated `bwf.rb` in the tap as `Formula/bwf.rb`
before advertising `brew install vcombey/tap/bwf`. Use `brew upgrade bwf`
for Homebrew installations.

The offline archive includes the SQL formatting packages under `node_modules`.
Review their licenses and corresponding source distribution before publishing
a CLI release. The lockfile pins
[prettier-plugin-sql-cst 0.27.0](https://github.com/nene/prettier-plugin-sql-cst/tree/357fa576e476b616bfce549d41b45fede43e22dc)
(GPL-3.0-or-later) and
[sql-parser-cst 0.48.0](https://github.com/nene/sql-parser-cst/tree/0eaf1fe23d636646dac0e6a50c6cc4888d6017ba)
(GPL-2.0-or-later). Both links point to the source used for the npm release.

To verify a local archive, run `python3 tests/cli.py build/release/*.tar.gz`
with a single matching archive. Run `python3 tests/cli.py --native` for the
checkout including the native development server and standalone binary.
