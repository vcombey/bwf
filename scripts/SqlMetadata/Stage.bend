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

def sessions(xs: Fields, +sql: String) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case (alias, Json.Str{+path}) <> rest:
      +tail = sessions(rest, sql)
      Text.choose(List<&2, Json.Json>, String.eq(sql, path) || String.eq(path,"bend-web-framework@0.1.1.0/Sql.bend"), Json.Str{alias ++ ".Session"} <> tail, tail)
    case _ <> rest: sessions(rest, sql)

def session_types(aliases: Json.Json, root: String) -> List<&2, Json.Json>:
  match aliases:
    case Json.Obj{xs}: sessions(xs, root ++ "/libs/sql/Sql.bend")
    case _: []

def headers() -> String:
  "import Base\nimport bend-web-framework@0.1.1.0/Sql.bend as Sql\nimport bend-web-framework@0.1.1.0/Text.bend as Text\n" ++
    "import bend-web-framework@0.1.1.0/Postgres.bend as Pg\nimport bend-web-framework@0.1.1.0/Json.bend as Json"

def context(+data: Json.Json, name: String) -> Lower.Context:
  +syntax = get(data, "syntax")
  Lower.Context{get(data, "path"), name, get(data, "source"), syntax, D.functions(Lex.Cursor{syntax, 0n}, []),
    session_types(Doc.get(data, "aliases"), get(data, "root")), Doc.get(data, "projections")}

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
        output : Reply <- compile(ctx, Lower.start(ctx, Json.Obj{[("imports", Json.Str{headers()})]}))
        write(output, file))
