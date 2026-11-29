import Base
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Plan is Data:
  Direct{entry: String}
  Staged{entry: String, database: Bool, contracts: Bool}

def plan(value: Json.Json) -> IO(Plan):
  match value:
    case Json.Str{entry}:
      do IO<Plan>:
        return Direct{entry}
    case Json.Arr{Json.Str{entry} <> Json.Boolean{db} <> Json.Boolean{api} <> Nil{}}:
      do IO<Plan>:
        return Staged{entry,db,api}
    case _: IO.die(Plan,1,"Invalid Bend project plan")

def inspect(+root: String, entry: String, +tmp: String, modern: Bool, store: String) -> IO(Plan):
  do IO<Plan>:
    out : String <- Host.run_for(root ++ "/scripts/bend-tool",["SqlSyntax","--plan",root,entry,tmp ++ "/source",tmp,
      Text.choose(String,modern,"modern","legacy"),store],1200000)
    value : Json.Json <- JF.parsed(Json.parse(out))
    plan(value)

def materialize(root: String, tmp: String, database: String) -> IO(Json.Json):
  do IO<Json.Json>:
    out : String <- Host.run_for("env",["DATABASE_URL=" ++ database,root ++ "/scripts/bend-tool","Stage","--prepared",tmp],1200000)
    JF.parsed(Json.parse(out))
