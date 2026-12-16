# __BWF_PROJECT_NAME__

Run the development server from this directory or one of its subdirectories.

```sh
bwf dev
```

Open the URL printed by the server. BWF starts at port 18088 and tries the
next port if necessary. To require one particular port, run
`bwf dev --port 8080` or set `BWF_PORT`. The URL stays the same through reloads.

Edit `routes/get.bend` to change the home page. Edit `routes/layout.bend` to change
the shared layout. Application configuration and server startup are in `main.bend`. The local `Env` module
reads required strings, strings with defaults, booleans and ports.

`openapi.yaml` describes the routes. Run `bwf sync` to create missing route
files. Use `bwf check` to check the project and `bwf test` to run
`tests/main.bend`. The starter needs no database. After adding the first SQL
migration in `Migrations/`, install PostgreSQL server tools and restart development.

Add sample rows to `Fixtures.sql` at the project root. BWF loads them on
first database creation and in isolated tests. Use `bwf db check` to validate
them. `bwf db reset` replaces local data with the current fixtures.

Commit `.bwf-project` with the application. Use `bwf doctor` for installation
diagnostics and `bwf upgrade` to preview an upgrade. To export static HTML,
run `bwf static`. The output is in `build/site/`. Use `--base-path /your-repository`
for a deployment under a URL prefix.
