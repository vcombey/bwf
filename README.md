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

Journal is BWF’s implementation of the RealWorld example app. Follow accounts, article publishing, and live comments from their OpenAPI routes through PostgreSQL to server-rendered HTML. [RealWorld](https://github.com/realworld-apps/realworld) · [Journal source](examples/canonical/) · [Build the Journal](https://vcombey.github.io/bwf/chapitres/journal/)

| RealWorld implementation | Nonblank application lines |
| --- | ---: |
| BWF Journal | 2,155 |
| React / Express | 2,876 |
| Phoenix / Ash LiveView | 3,972 |
| Django tutorial | 1,527 |

Counts exclude CSS, tests, and generated output. Feature coverage varies by implementation. [Source revisions, counting method, and reload benchmarks](docs/journal-benchmarks.md)

## License

[MIT](LICENSE)
