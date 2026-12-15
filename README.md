# BWF · Bend Web Framework

Build full-stack web apps in Bend. BWF checks your routes, views, and PostgreSQL queries at build time.

[Website and demos](https://vcombey.github.io/bwf/) · [Guide](https://vcombey.github.io/bwf/guide/) · [Guide en français](https://vcombey.github.io/bwf/fr/guide/)

- **One OpenAPI contract.** Generate routes and Bend types from an OpenAPI file. Check path and query parameters, forms, and controller responses against that contract.
- **TypedSQL.** Write arbitrary SQL queries directly in Bend. PostgreSQL checks them against your migrated schema, and BWF checks parameters and result columns against your Bend types.
- **Server-rendered HTML.** Write typed inline HTML in `.bend` files and use HTMX to update parts of the page with links and forms.
- **Real-time collaboration.** Keep shared state in PostgreSQL. When a change commits, BWF refreshes every open view watching that data, across users and tabs.
- **Laws and proofs.** Write rules about your application in Bend and let the compiler check their proofs.
- **Typed translations.** Import MessageFormat 2 catalogs and catch missing messages or mismatched arguments at build time.

## Start a project

On macOS or Linux, install Git, Node.js 22 (22.12 or later) with npm, Bun, Clang, and the libyaml development headers. [System packages and troubleshooting](https://vcombey.github.io/bwf/chapitres/installation/)

Run this block from a terminal in a directory where you want to create the sibling folders `bwf` and `my-site`.

```sh
git clone https://github.com/vcombey/bwf.git &&
cd bwf &&
npm ci &&
./scripts/bwf new ../my-site &&
cd ../my-site &&
../bwf/scripts/bwf dev
```

The first launch downloads BWF’s pinned Bend compiler and builds its development tools. Wait for `server.listening`, then open [localhost:18088](http://127.0.0.1:18088/) and edit `routes/get.bend`. Edit `routes/layout.bend` to change the shared document. The starter runs without a PostgreSQL server.

## BendHub

[Bend Web Framework on BendHub](https://hub.bend-lang.com/n/bend-web-framework)
provides the runtime modules for Bend 2.0.41. Import them directly from any directory.

```bend
import Base
import bend-web-framework@0.1.1.0/Html.bend as Html

def main() -> String:
  Html.escape("<BWF>")
```

Use the BWF CLI for inline HTML, TypedSQL, generated routes and browser assets.
[Package and release instructions](docs/development.md#framework-package-and-development-typechecking)

## HTTP and deployment

BWF serves HTTP/1.1 directly. Both native and Bun builds include llhttp, so there is no separate parser to install. For public deployments, put a reverse proxy such as Nginx or Caddy in front of BWF to handle HTTPS and negotiate HTTP/2 or HTTP/3. BWF does not install or start a proxy. See the [deployment notes](docs/design.md#reverse-proxy) for an optional Caddy configuration.

## Explore the Journal

Journal is BWF’s implementation of the RealWorld example app. Follow accounts, article publishing, and live comments from their OpenAPI routes through PostgreSQL to server-rendered HTML. [RealWorld](https://github.com/realworld-apps/realworld) · [Journal source](examples/canonical/) · [Explore the Journal](https://vcombey.github.io/bwf/chapitres/journal/)

| Selected RealWorld implementation | Nonblank lines, client + server |
| --- | ---: |
| **Ours !** | **2,317** |
| Next.js + tRPC | 2,824 |
| Vue + FastAPI | 4,021 |
| React + Django Ninja | 4,139 |
| React + Express | 4,191 |
| Angular + Spring Boot | 4,449 |
| React + ASP.NET Core | 6,300 |

Counts include application styles, contracts, and database migrations. Feature coverage varies by implementation. [Source revisions, counting method, and reload benchmarks](docs/journal-benchmarks.md)

## License

[MIT](LICENSE)
