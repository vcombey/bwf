# __BWF_PROJECT_NAME__

Run the development server from this directory.

```sh
bwf dev
```

Open [localhost:18088](http://127.0.0.1:18088/). Development uses Bun and local
PostgreSQL server tools. Set `BWF_PORT` to choose another HTTP port.

`openapi.yaml` describes the routes. `Controller/Home.bend` handles the home
route, `View/Home.bsx` renders it and `static/site.css` styles it. Add
database migrations to `Migrations/` as the application grows.

To export the home page as HTML, run `bwf static`. The output is in
`build/site/`. For a GitHub Pages project site, pass
`--base-path /your-repository`.
