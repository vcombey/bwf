# Journal

Journal is a standalone Bwf application. To use it from its own repository,
copy this directory, including `.bwf-project`, and put the installed Bwf
`scripts` directory on `PATH`. Run the commands from the Journal directory.

With Node.js, npm, Bun, PostgreSQL tools and libyaml available, install the
browser dependencies and start the application.

```sh
npm ci
bwf dev
```

Open `http://127.0.0.1:18088/` after the development server starts. The
application uses `main.bend` as its entry point, serves `static/`, and runs
the migrations in `Migrations/`. Bwf resolves the `Bwf.*`
imports and installs the Bend library package under `.bwf/bend-lib/`.
Set `BWF_PORT` when you need to run Journal on another HTTP port.

The [Journal schema migration](Migrations/007_journal_schema.sql) creates the
current schema in a fresh database. It also upgrades databases that have applied
`005_render_subscriptions.sql` or `006_native_uuid_keys.sql`, preserving
existing data and article URLs.

If your database is older than migration 005, first run `bwf-migrate` with the
`examples/canonical/Application/Migrations` directory from Bwf commit
`4a6101a`. Then run `bwf migrate` from the Journal directory with the same
`DATABASE_URL`.

To inspect the Bend code for the saved OpenAPI contract, run this command.

```sh
bwf-openapi-source openapi.yaml
```

The command prints the path to
`generated/openapi/openapi.yaml.bend`. The Bend language
server can use the same command for go to definition.

## Verify the Journal laws

From the Journal directory, check [the laws](LAWS.bend) and their
[proofs](PROOF.bend).

```sh
bwf check --entry PROOF.bend
```

Bend reports `All terms check.` when it accepts every proof. The laws cover
form validation, generated routes, feed navigation, and response selection.
The Bwf test suite runs the same proof check for both targets.
The Journal's HTTP tests cover the execution of queries and authorization
against PostgreSQL.
