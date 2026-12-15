# __BWF_PROJECT_NAME__

Run the development server from this directory with the launcher from your
sibling `bwf` checkout.

```sh
../bwf/scripts/bwf dev
```

Open [localhost:18088](http://127.0.0.1:18088/). Set `BWF_PORT` to choose
another HTTP port.

If you installed `bwf` on your `PATH`, you can run `bwf dev` from this directory.

`openapi.yaml` describes the routes, and `routes/` holds one `.bend` file per
HTTP verb (`GET /` uses `routes/get.bend`, `GET /articles/{slug}` uses
`routes/articles/_slug/get.bend`), with HTML right inside the route files. Run
`../bwf/scripts/bwf sync` to scaffold missing routes from `openapi.yaml`. Bwf
wires the router internally at build time. `routes/layout.bend` defines the shared HTML
layout and `static/site.css` styles it. Add database migrations to `Migrations/`
as the application grows. Install the PostgreSQL server tools and restart `dev`
after adding the first SQL migration. Use `BWF_DEV_DATABASE=1` to start
PostgreSQL before adding the first migration.

To export the home page as HTML, run `../bwf/scripts/bwf static`. The output is in
`build/site/`. For a GitHub Pages project site, pass
`--base-path /your-repository`.
