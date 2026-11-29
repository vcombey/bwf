import Base
import ./Probe.bend as Probe
import ../scripts/Tooling/Host.bend as Host
import ../scripts/Tooling/Document.bend as Doc
import ../libs/json/Json.bend as Json

def rendered(result: Result<&2, &2, String, String>) -> IO(String):
  match result:
    case Done{value}:
      do IO<String>:
        return value
    case Fail{error}: IO.die(String, 1, error)

def response(lines: List<&2, String>) -> IO(Json.Json):
  match lines:
    case _ <> answer <> _: Probe.parse(Json.parse(answer))
    case _: IO.die(Json.Json, 1, "Metadata worker did not reply")

def run(program: String, args: List<String>, request: List<&2, Json.Json>) -> IO(Json.Json):
  do IO<Json.Json>:
    text : String <- rendered(Json.render(Json.Arr{request}))
    result : U32 & (String & String) <- Probe.command(program, args, text ++ "\n")
    out : String <- Host.process_result(result)
    response(String.lines(out))

def ok(reply: Json.Json) -> IO(Json.Json):
  match reply:
    case Json.Obj{("ok", value) <> Nil{}}:
      do IO<Json.Json>:
        return value
    case _: IO.die(Json.Json, 1, Doc.text(Doc.get(reply, "error")))

type Database is Data:
  Database{tool: String, url: String}

def request(db: Database, args: List<&2, Json.Json>) -> IO(Json.Json):
  Database{tool, address} = db
  do IO<Json.Json>:
    reply : Json.Json <- run("env", ["DATABASE_URL=" ++ address, tool], args)
    ok(reply)

def execute(db: Database, sql: String) -> IO(Json.Json):
  request(db, [Json.Str{"exec"}, Json.Str{sql}])

def describe(db: Database, sql: String, params: Json.Json) -> IO(Json.Json):
  request(db, [Json.Str{"describe"}, Json.Str{sql}, params, Json.Boolean{True{}}])

def cell(rows: Json.Json) -> String:
  match rows:
    case Json.Arr{Json.Arr{Json.Str{text} <> _} <> _}: text
    case _: ""
