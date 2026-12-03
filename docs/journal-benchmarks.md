# Journal benchmarks

Journal is BWF’s implementation of the RealWorld example app. The source-size comparison uses public RealWorld implementations. The development timings use historical Haskell and Lean ports of Journal. [RealWorld specification](https://github.com/realworld-apps/realworld)

## Application source size

Each total includes the browser interface and the server that persists its data. The selection shows RealWorld implementations that are larger than Journal and use widely adopted web technologies. Feature coverage and implementation choices vary across repositories. [2026 Stack Overflow Developer Survey](https://survey.stackoverflow.co/2026/technology/data/web-framework)

| Implementation | Nonblank lines | Measured sources |
| --- | ---: | --- |
| **BWF Journal** | **2,317** | [Journal `6cc4f53`](https://github.com/vcombey/bwf/tree/6cc4f53c476400bf612a8912e4ba804af18b14ec/examples/canonical) |
| Next.js + tRPC | 2,824 | [Next.js `1413fb9`](https://github.com/gutentag2012/realworld-nextjs-trpc-prisma/tree/1413fb9cc94409bdb47d904f9895084b050e900c) |
| Vue + FastAPI | 4,021 | [Vue `b14ba50`](https://github.com/mutoe/vue3-realworld-example-app/tree/b14ba5011cf9cc97babfcd7ca99dcfbb058862e7) (1,820) and [FastAPI `029eb77`](https://github.com/nsidnev/fastapi-realworld-example-app/tree/029eb7781c60d5f563ee8990a0cbfb79b244538c) (2,201) |
| React + Django Ninja | 4,139 | [React `53b0b4c`](https://github.com/khaledosman/react-redux-realworld-example-app/tree/53b0b4c0b8c371053a8d082ff9a42bfae68f3755) (2,910) and [Django Ninja `33b88f1`](https://github.com/c4ffein/realworld-django-ninja/tree/33b88f12b9d1b67bf26c330d5d293478fc97d797) (1,229) |
| React + Express | 4,191 | [React and Express `5e127d8`](https://github.com/TonyMckes/conduit-realworld-example-app/tree/5e127d8569b300e0a21dc2c20ea680da4967b1aa) (3,098 client and 1,093 server) |
| Angular + Spring Boot | 4,449 | [Angular `bbd2483`](https://github.com/TomislavVinkovic/realworld-app-angular-v20/tree/bbd2483377be225ff2d87086a6af304f771a854a) (2,004) and [Spring Boot `93e018e`](https://github.com/1chz/realworld-java21-springboot3/tree/93e018e9a769dadae5a80b922d649bd7c79545cd) (2,445) |
| React + ASP.NET Core | 6,300 | [React `53b0b4c`](https://github.com/khaledosman/react-redux-realworld-example-app/tree/53b0b4c0b8c371053a8d082ff9a42bfae68f3755) (2,910) and [ASP.NET Core `0b35992`](https://github.com/realworld-apps/aspnetcore-realworld-example-app/tree/0b3599256ed4acbf839f10d5cc265f09f942135e) (3,390) |

Use `git ls-files` at each revision and count lines whose trimmed text is nonempty. Include comments, application styles, runtime configuration, application-owned schemas, and versioned migrations. Exclude tests and fixtures, lockfiles, seed data, proof files, tool configuration, shared third-party assets and specs, and generated clients and build output. When the client and server live in separate repositories, add the source counts for the two apps that target the RealWorld REST API. [RealWorld API and frontend compatibility](https://github.com/realworld-apps/realworld)

- **BWF.** Count `.bend`, `.bsx`, `.yaml`, `.sql`, `.mjs`, `.css`, and `messages.mf2.json` in `examples/canonical/`, excluding `LAWS.bend` and `PROOF.bend`. This includes the OpenAPI and SQL sources used by the generators.
- **Next.js.** Count `.ts`, `.tsx`, `.mjs`, and `.css` in `src/`, plus `next.config.mjs` and `prisma/schema.prisma`. The total includes `src/pages/api/` and `src/server/` as well as the React pages and components. The unused duplicate `public/globals.css` is excluded.
- **React and Express.** For the combined app, count `.js`, `.jsx`, and `.css` in `backend/` and `frontend/src/`, plus `frontend/index.html`. Exclude `backend/seeders/` and test files. For the standalone React client, count the same extensions in `src/` plus `public/index.html`, excluding tests and `setupTests.js`.
- **Vue and Angular.** Count Vue's `.ts`, `.vue`, and `.css` files in `src/` plus `index.html`, excluding tests, `env.d.ts`, and the generated `src/services/api.ts`. Count Angular's `.ts`, `.html`, `.css`, and `.scss` files in `src/`, excluding tests.
- **Django Ninja and FastAPI.** Count Django's `.py` files in `apps/`, `config/`, and `helpers/` plus `manage.py`, excluding `tests.py`. Count FastAPI's `.py` and `.sql` files in `app/`.
- **Spring Boot and ASP.NET Core.** Count Spring's `.java`, `.yaml`, `.yml`, `.sql`, and `.properties` files in `module/**/src/main/` and `server/**/src/main/`. Count ASP.NET Core's `.cs` and `appsettings*.json` files in `src/`, excluding migration designers and model snapshots.

## Time from save to updated HTTP response

These are historical local measurements from November 29, 2026, recorded at benchmark revision `6096780`. The runner edited a controller, a view, or the database schema and waited for the expected change in the HTTP response. Dependencies and toolchains were already installed. Each cell is the median of six trials in seconds. [Raw timing data](benchmarks/journal-reload.csv)

| Journal implementation | Controller | View | Schema |
| --- | ---: | ---: | ---: |
| BWF / Bun | 0.905 | 1.031 | 1.749 |
| BWF native | 4.987 | 4.394 | 5.527 |
| Haskell / GHCi | 0.536 | 0.553 | 0.934 |
| Haskell native | 2.081 | 2.526 | 2.559 |
| Lean / VM | 1.918 | 2.589 | 4.119 |
| Lean native | 3.466 | 3.978 | 5.469 |

In a second series, the runner alternated which target went first across six pairs of fresh development sessions. Both targets received the same three edits in the same order within each pair. The median reload remained lower for GHCi in all three scenarios.

| Paired run | Controller | View | Schema |
| --- | ---: | ---: | ---: |
| BWF / Bun | 1.885 | 2.014 | 4.162 |
| Haskell / GHCi | 1.286 | 1.206 | 2.513 |
