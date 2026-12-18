import Base
import ../../libs/http/Text.bend as Text
import ./Lower.bend as Lower
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Document.bend as Doc
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def Fields() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

def Reply() -> Type:
  Result<&1, &1, U32 & String, Json.Json>

def get(+input: Json.Json, name: String) -> String:
  Doc.text(Doc.get(input, name))

def imported_types(xs: Fields, +root: String) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case (+alias, Json.Str{+path}) <> rest:
      +tail = imported_types(rest, root)
      +package : String = "bend-web-framework@0.1.2.0/"
      +kind = Text.choose(String, String.eq(path,root ++ "/libs/sql/Sql.bend") || String.eq(path,package ++ "Sql.bend"), ".Session",
        Text.choose(String, String.eq(path,root ++ "/src/Bwf/Action.bend") || String.eq(path,package ++ "Action.bend"), ".Task",
          Text.choose(String, String.eq(path,root ++ "/src/Bwf/ErrorPage.bend") || String.eq(path,package ++ "ErrorPage.bend"), ".Error","")))
      Text.choose(List<&2, Json.Json>, String.is_empty(kind), tail, Json.Str{alias ++ kind} <> tail)
    case _ <> rest: imported_types(rest, root)

def scope_types(aliases: Json.Json, root: String) -> List<&2, Json.Json>:
  match aliases:
    case Json.Obj{xs}: imported_types(xs, root)
    case _: []

def headers(+provider: String, +sql_module: String) -> String:
  "import Base\nimport " ++ sql_module ++ " as Sql\nimport bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
    "import " ++ Host.parent(sql_module) ++ "/Postgres.bend as Pg\nimport bend-web-framework@0.1.2.0/Json.bend as Json" ++
    Text.choose(String,String.is_empty(provider),"","\nimport " ++ provider ++ " as Gen")

def context(+data: Json.Json, name: String) -> Lower.Context:
  +syntax = get(data, "syntax")
  Lower.Context{get(data, "path"), name, get(data, "source"), D.mask(Lex.Cursor{syntax,0n}), D.functions(Lex.Cursor{syntax, 0n}, []),
    scope_types(Doc.get(data, "aliases"), get(data, "root")), Doc.get(data, "projections"), Doc.get(data, "parameters")}

def write(output: Reply, target: String) -> IO(Reply):
  match output:
    case Done{Json.Arr{lowered <> Json.Str{code} <> positions <> Nil{}}}:
      do IO<Reply>:
        Host.write(target, code)
        return Done{Json.Arr{[lowered, positions]}}
    case Fail{error}:
      do IO<Reply>:
        return Fail{error}
    case _:
      do IO<Reply>:
        return Fail{(1, "Invalid TypedSQL module output")}

def stage(+input: Json.Json, compile: Lower.Context -> Lower.Step -> IO(Reply)) -> IO(Reply):
  +path = get(input, "path")
  +directory = get(input, "directory")
  do IO<Reply>:
    short : String <- Hash.digest(path, 12n)
    +module : String = "BwfSql_" ++ short
    +file : String = directory ++ "/" ++ module ++ ".bend"
    exists : Bool <- Host.is_file(file)
    Lex.select(IO(Reply), exists, _ => do IO<Reply>: return Fail{(2, path ++ ": internal SQL module conflicts with " ++ module ++ ".bend")}, _ =>
      do IO<Reply>:
        +ctx : Lower.Context = context(input, module)
        output : Reply <- compile(ctx, Lower.start(ctx, Json.Obj{[("imports", Json.Str{headers(get(input,"provider"),get(input,"sqlModule"))})]}))
        write(output, file))
