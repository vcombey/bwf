# BWF · Bend Web Framework

Build full-stack web apps in Bend. BWF checks your routes, views, and PostgreSQL queries at build time.

[Website and demos](https://vcombey.github.io/bwf/) · [Guide](https://vcombey.github.io/bwf/guide/) · [Guide en français](https://vcombey.github.io/bwf/fr/guide/)

- **One OpenAPI contract.** Generate routes and Bend types from an OpenAPI file. Check path and query parameters, forms, and controller responses against that contract.
- **TypedSQL.** Write arbitrary SQL queries directly in Bend. PostgreSQL checks them against your migrated schema, and BWF checks parameters and result columns against your Bend types.
- **Server-rendered HTML.** Write typed BSX views and use HTMX to update parts of the page with links and forms.
- **Real-time collaboration.** Keep shared state in PostgreSQL. When a change commits, BWF refreshes every open view watching that data, across users and tabs.
- **Laws and proofs.** Write rules about your application in Bend and let the compiler check their proofs.
- **Typed translations.** Import MessageFormat 2 catalogs and catch missing messages or mismatched arguments at build time.

## Start a project

Install Node.js 20 or later, npm, Bun, Clang, and the libyaml development headers. BWF downloads its pinned Bend toolchain on first use. [Installation guide](https://vcombey.github.io/bwf/chapitres/installation/)

```sh
git clone https://github.com/vcombey/bwf.git
cd bwf
npm ci
./scripts/bwf new ../my-site
cd ../my-site
../bwf/scripts/bwf dev
```

Open [localhost:18088](http://127.0.0.1:18088/) and edit `View/Home.bsx`. The starter runs without a PostgreSQL server.

## Explore the Journal

The Journal is a complete example app for publishing articles and reading live comments. Follow a feature from its OpenAPI route through the controller, PostgreSQL query, and BSX view. [Journal source](examples/canonical/) · [Build the Journal](https://vcombey.github.io/bwf/chapitres/journal/)

## License

[MIT](LICENSE)
