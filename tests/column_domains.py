"""Generate real codecs from validated PostgreSQL constraints in an isolated app."""
import json
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
with TemporaryDirectory() as tmp:
    app = Path(tmp)
    (app/".bwf-project").write_bytes((ROOT/"templates/application/.bwf-project").read_bytes())
    (app/"Migrations").mkdir()
    (app/"Migrations/001.sql").write_text("""
        CREATE TYPE workflow AS ENUM ('ready','in-progress','done');
        CREATE TABLE tasks (
            id uuid PRIMARY KEY,
            state workflow NOT NULL,
            name text NOT NULL CHECK (length(trim(name)) > 0 AND length(name) <= 8),
            content text CHECK (char_length(content) BETWEEN 1 AND 20),
            priority integer NOT NULL CHECK (priority >= 1 AND priority < 4),
            optional text CHECK (length(optional) > 10 OR optional = ''),
            legacy text
        );
        ALTER TABLE tasks ADD CHECK (length(legacy) > 10) NOT VALID;
    """)
    (app/"openapi.json").write_text(json.dumps({
        "openapi":"3.1.0", "info":{"title":"Domains","version":"1"}, "paths":{},
        "components":{"schemas":{
            "State":{"$ref":"./Gen/Db.openapi.yaml#/components/schemas/TaskState"},
            "Dictionary":{"type":"object","additionalProperties":{"type":"string"}},
            "CalendarDay":{"type":"string","format":"date","x-bwf-validate-format":True}
        }},
        "x-bwf-models":["State","Dictionary","CalendarDay"]
    }))
    (app/"main.bend").write_text('''import Base
import ./Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def query(db: String, state: Gen.TaskState) -> IO(Sql.Outcome(List<&2, Gen.TaskState>)):
  sql(db) """UPDATE tasks SET state = ${state} RETURNING state"""

def accepted(-A: Data, result: Sql.Outcome(A)) -> Bool:
  match result:
    case Done{_}: True{}
    case _: False{}

def enum_value(result: Sql.Outcome(Gen.TaskState)) -> Bool:
  match result:
    case Done{state}: String.eq(Gen.encode_TaskState(state), "in-progress")
    case _: False{}

def roundtrip(value: Sql.Outcome(Gen.Dictionary)) -> Bool:
  match value:
    case Fail{_}: False{}
    case Done{map}: accepted(Gen.Dictionary, Gen.read_json_Dictionary(Gen.json_Dictionary(map)))

def verify(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS PostgreSQL domains")
    case False{}: IO.die(Unit, 1, "Unexpected PostgreSQL domain")

def main() -> IO(Unit):
  verify(roundtrip(Gen.make_Dictionary([("x","a"),("y","b")])) &&
    Bool.not(accepted(Gen.Dictionary, Gen.make_Dictionary([("x","a"),("x","b")]))) &&
    Gen.valid_CalendarDay("2000-02-29") && Bool.not(Gen.valid_CalendarDay("1900-02-29")) &&
    enum_value(Gen.db_cell_TaskState(Some{"in-progress"})) &&
    Bool.not(accepted(Gen.TaskState, Gen.decode_TaskState("unknown"))) &&
    Gen.valid_TaskName("é") && Bool.not(Gen.valid_TaskName("   ")) &&
    Bool.not(Gen.valid_TaskName("123456789")) &&
    Gen.valid_TaskContent("x") && Bool.not(Gen.valid_TaskContent("")) &&
    Gen.valid_TaskPriority(3) && Bool.not(Gen.valid_TaskPriority(4)))
''')
    for backend in ("js", "native"):
        run([ROOT/"scripts/bwf","test","--target",backend,"--entry","main.bend"],cwd=app,check=True)
    schemas=json.loads((app/"Gen/Db.openapi.yaml").read_text().split("\n",1)[1])["components"]["schemas"]
    assert schemas["TaskState"]["enum"] == ["ready","in-progress","done"]
    assert schemas["TaskName"] == {"type":"string","pattern":"[^ ]","minLength":1,"maxLength":8}
    assert schemas["TaskContent"] == {"type":"string","minLength":1,"maxLength":20}
    assert schemas["TaskOptional"] == schemas["TaskLegacy"] == {"type":"string"}
