# Journal benchmarks

Journal is BWF’s implementation of the RealWorld example app. The source-size comparison uses public RealWorld implementations. The development timings use historical Haskell and Lean ports of Journal. [RealWorld specification](https://github.com/realworld-apps/realworld)

## Application source size

The counts use nonblank lines in tracked application files, including comments, templates, runtime configuration, translation catalogs, and checked-in database migrations. They exclude CSS, tests, proof files, demo data, dependencies, and generated build output.

| Implementation | Files | Nonblank lines | Measured revision |
| --- | ---: | ---: | --- |
| BWF Journal | 45 | 2,155 | [`f37bff8`](https://github.com/vcombey/bwf/tree/f37bff898cdb3e4a9de3333e41c28e016ffa183e/examples/canonical) |
| React / Express | 124 | 2,876 | [`5e127d8`](https://github.com/TonyMckes/conduit-realworld-example-app/tree/5e127d8569b300e0a21dc2c20ea680da4967b1aa) |
| Phoenix / Ash LiveView | 86 | 3,972 | [`0ee23df`](https://github.com/team-alembic/realworld/tree/0ee23dfb2ff0b93e9483c910d30f737b710b2509) |
| Django tutorial | 43 | 1,527 | [`a4a29fc`](https://github.com/harabat/django-htmx/tree/a4a29fc86bde08c7436962bf8e9671226b29bbf9) |

The implementations cover different features. For example, Journal includes a typed OpenAPI contract and live comment updates. The Django tutorial uses generic views and model forms and serves its feeds without pagination. [Django feed implementation](https://github.com/harabat/django-htmx/blob/a4a29fc86bde08c7436962bf8e9671226b29bbf9/conduit/articles/views.py)

Use `git ls-files` at each revision and count lines whose trimmed text is nonempty in the following paths.

- **BWF.** Count `.bend`, `.bsx`, `.yaml`, `.sql`, `.mjs`, and `messages.mf2.json` in `examples/canonical/`, excluding `LAWS.bend` and `PROOF.bend`.
- **React / Express.** Count `.js` and `.jsx` in `backend/` and `frontend/src/`, plus `frontend/index.html`. Exclude `backend/seeders/`, `*.test.js`, and `setupTests.js`.
- **Phoenix / Ash LiveView.** Count `.ex`, `.exs`, `.heex`, `.js`, and `.po` in `lib/`, `assets/js/`, `config/`, `priv/repo/migrations/`, and `priv/gettext/`. Exclude `config/test.exs`.
- **Django.** Count `.py` and `.html` in `conduit/` and `config/`, plus `manage.py`. Exclude `tests.py`.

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
