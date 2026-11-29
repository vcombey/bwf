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
the migrations in `Application/Migrations/`. Bwf resolves the `Bwf.*`
imports and installs the Bend library package under `.bwf/bend-lib/`.
Set `BWF_PORT` when you need to run Journal on another HTTP port.

To inspect the Bend code for the saved OpenAPI contract, run this command.

```sh
bwf-openapi-source Application/Journal.openapi.yaml
```

The command prints the path to
`generated/openapi/Application/Journal.openapi.yaml.bend`. The Bend language
server can use the same command for go to definition.
