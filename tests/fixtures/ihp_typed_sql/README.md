# IHP TypedSQL compatibility cases

This suite tracks IHP at `ee327fe4c87161fbe8bf2b5c259ba415f586605c`. It
uses the upstream schema and SQL examples under IHP's MIT license. The
compiler and runtime fixtures are expressed in Bend.

| Upstream suite | Cases | Bwf coverage |
| --- | ---: | --- |
| [TypedSQL package](https://github.com/digitallyinduced/ihp/blob/ee327fe4c87161fbe8bf2b5c259ba415f586605c/ihp-typed-sql/Test/Test/TypedSqlSpec.hs) | 119 | `compile.json` ports the 68 compile-fail and compile-pass cases. `analysis.json` ports the 39 parser cases through PostgreSQL. `extra.json`, `runtime.json`, the private database lifecycle tests, and `platform.json` cover the grouped compile, runner and lifecycle cases and record the gaps. |
| [Request-scoped runners](https://github.com/digitallyinduced/ihp/blob/ee327fe4c87161fbe8bf2b5c259ba415f586605c/ihp/Test/Test/TypedSqlSpec.hs) | 5 | `runtime.json` checks the equivalent statements and results. `extra.json` exercises missing codecs and command contracts. `Sessions.bend` exercises the native typed pipeline. `platform.json` records pagination. |
| [IHP app integration](https://github.com/digitallyinduced/ihp/blob/ee327fe4c87161fbe8bf2b5c259ba415f586605c/integration-test/Test/TypedSqlSpec.hs) | 2 | Bend checks the inferred types for the read and the parameterized update. PostgreSQL verifies their values with the prepared SQL. Bwf's native application smoke test exercises the HTTP routes. |
| [Hasql adapter](https://github.com/digitallyinduced/ihp/blob/ee327fe4c87161fbe8bf2b5c259ba415f586605c/ihp-typed-sql/Test/Test/HasqlAdapterSpec.hs) | 4 | `Adapter.bend` reads 80,000 rows, checks a 1 MiB bytea and checks rollback after the second write fails. `Sessions.bend` checks same-connection reuse after rollback and active cancellation against a size-one pool. |

A projected `SqlRow` maps to Bwf's positional tuple. Some inferred types
are more precise in Bwf, including `IS NULL`, `CASE` with all non-null
branches, and unions whose branches all project non-null values. Their
negative cases verify that an incorrect nullable field type is rejected.

IHP's star-rejection cases are tested as expansion cases. Projection and
insert target column lists are frozen by PostgreSQL at build time. Array
elements are individually typed as `Maybe`, since PostgreSQL accepts NULL
elements inside a non-NULL array. `Codecs.bend` exercises this and verifies
that a compiled enum query works when its runtime OID differs.

The build supervisor tests kill the compilation owner and check cleanup
both after PostgreSQL starts and while initdb is running. IHP-specific idle
shutdown and stale-cluster scanning cases are classified separately because
Bwf uses an owner-lifetime pipe and fresh child processes.

Run `python3 tests/ihp_typed_sql.py`. Feature gaps and architecture-specific
cases are printed by name. `--require-parity` fails on feature gaps. The reported
counts are Bwf assertions, which include multiple assertions for grouped
IHP cases.

The runtime matrix checks Bend's generated contracts and compares the rows
returned by prepared PostgreSQL statements. The native adapter and the
regular TypedSQL fixture separately exercise the generated Bend decoders
on the libpq effect.

`Savepoints.bend` exercises nested transactions through the public SQL session
API on a size-one pool. It covers recovery after a failed SQL statement,
three levels of nesting, outer rollback, swallowed SQL errors and cancellation.
The savepoint cases follow [IHP PR #2868](https://github.com/digitallyinduced/ihp/pull/2868).
