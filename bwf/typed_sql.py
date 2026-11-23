"""Generate the typed Bend wrapper and foreign call for a PostgreSQL statement."""

import json

from psycopg.pq import ExecStatus

from .project import IDENTIFIER
from .template import bend_string


TYPES = {16: "Bool", 25: "String", 1043: "String"}
ROWS = "List<&2, Row>"


def check_result(result):
    if result.status != ExecStatus.COMMAND_OK:
        raise ValueError(result.error_message.decode("utf-8", errors="replace").strip())


def describe(connection, statement):
    pg = connection.pgconn
    data = statement.encode("utf-8")
    if b"\0" in data:
        raise ValueError("NUL in SQL source")
    check_result(pg.prepare(b"", data))
    result = pg.describe_prepared(b"")
    check_result(result)
    parameters = tuple(result.param_type(i) for i in range(result.nparams))
    columns = []
    names = set()
    for i in range(result.nfields):
        name = result.fname(i).decode("utf-8")
        if not IDENTIFIER.fullmatch(name) or name in names:
            raise ValueError(f"expected a unique lower-case column alias, got {name!r}")
        columns.append((name, result.ftype(i)))
        names.add(name)
    if not columns:
        raise ValueError("expected a row-returning statement")
    for oid in (*parameters, *(oid for _, oid in columns)):
        if oid not in TYPES:
            raise ValueError(f"unsupported PostgreSQL type OID {oid}")
    return parameters, columns


def bend_module(name, statement, parameters, columns):
    bindings = [f"arg{i}" for i in range(1, len(parameters) + 1)]
    params = ", ".join(f"{arg}: {TYPES[oid]}" for arg, oid in zip(bindings, parameters))
    fields = ", ".join(f"col_{col}: Maybe<&2, {TYPES[oid]}>" for col, oid in columns)
    encoded = [f"Pg.bool_text({arg})" if oid == 16 else arg
               for arg, oid in zip(bindings, parameters)]
    payload = ' ++ "\\0" ++ '.join(encoded) or '""'
    values = [f"field{i}" for i in range(len(columns))]
    pattern = " <> ".join([*values, "rest"])
    decoded = ", ".join(
        f"Pg.{'bool' if oid == 16 else 'text'}_field({arg})"
        for arg, (_, oid) in zip(values, columns)
    )
    partial = ""
    if len(columns) > 1:
        partial = f'    case _:\n      IO.die({ROWS}, 1, "Incomplete PostgreSQL row")\n'
    return f"""import Base
import ./bwf_postgres.bend as Pg

type Params is Data:
  Params{{{params}}}

type Row is Data:
  Row{{{fields}}}

def fetch(query: String, bindings: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./query_{name}.c"

def decode(fields: List<&2, String>) -> IO({ROWS}):
  match fields:
    case []:
      IO.pure({ROWS}, [])
    case {pattern}:
      do IO<{ROWS}>:
        tail : {ROWS} <- decode(rest)
        return Row{{{decoded}}} <> tail
{partial}
def unpack(wire: String) -> IO({ROWS}):
  match wire:
    case SNil{{}}:
      IO.pure({ROWS}, [])
    case SCon{{_, _}}:
      decode(String.split(wire, Chr{{0}}))

def run(params: Params) -> IO({ROWS}):
  match params:
    case Params{{{", ".join(bindings)}}}:
      do IO<{ROWS}>:
        wire : String <- IO.try(String, fetch({bend_string(statement)}, {payload}))
        unpack(wire)
"""


def c_module(name, parameters, columns):
    args = ", ".join(map(str, parameters)) or "0"
    oids = ", ".join(str(oid) for _, oid in columns)
    names = ", ".join(json.dumps(column) for column, _ in columns)
    return f"""#include "bwf_postgres.h"

static Term bwf_query_{name}(Env e, Term *fields, IoWork *work) {{
  (void)work;
  static const Oid parameters[] = {{ {args} }};
  static const Oid columns[] = {{ {oids} }};
  static const char *const names[] = {{ {names} }};
  return bwf_select(e, fields, {len(parameters)}, parameters, {len(columns)}, columns, names);
}}

static void __attribute__((constructor)) bwf_register_{name}(void) {{
  io_eff(CID(fetch), bwf_query_{name});
}}
"""
