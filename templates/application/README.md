# __BWF_PROJECT_NAME__

Run the development server from this directory.

```sh
bwf dev
```

With a sibling Bwf checkout, run `../bwf/scripts/bwf dev`. Open
[localhost:18088](http://127.0.0.1:18088/). Set `BWF_PORT` to choose another
HTTP port.

`openapi.yaml` describes the routes. `Controller/Home.bend` handles the home
route, `View/Home.bsx` renders it and `static/site.css` styles it. Add
database migrations to `Migrations/` as the application grows. Install the
PostgreSQL server tools and restart `dev` after adding the first SQL migration.
Use `BWF_DEV_DATABASE=1` to start PostgreSQL before adding the first migration.

To export the home page as HTML, run `bwf static`. The output is in
`build/site/`. For a GitHub Pages project site, pass
`--base-path /your-repository`.
