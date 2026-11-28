import Base
import ./Lower.bend as Lower
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Document.bend as Doc
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def Fields() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

def Reply() -> Type:
  Result<&1, &1, U32 & String, Json.Json>

def get(+input: Json.Json, name: String) -> String:
  Doc.text(Doc.get(input, name))

def model(maybe: Maybe<&2, Json.Json>, +name: String) -> Json.Json:
  match maybe:
    case Some{fields}: Json.Arr{[Json.Str{name}, fields]}
    case None{}: Json.Str{"Unknown Bwf.Db model " ++ name ++ " in the migrated database"}

def definition(record: Json.Json, prefix: String, name: String) -> Json.Json:
  match record:
    case Json.Arr{Json.Str{ctor} <> fields <> Nil{}}: Json.Arr{[Json.Str{prefix ++ ctor}, fields]}
    case _: Json.Str{"SQL record " ++ name ++ " must be a non-generic Bend Data type with one named-field constructor"}

def local(source: String, member: String, prefix: String, name: String) -> Json.Json:
  definition(D.record(Lex.Cursor{D.mask(Lex.Cursor{source, 0n}), 0n}, member), prefix, name)

def declared(mod: Maybe<&2, Json.Json>, source: String, +name: String, alias: String, member: String) -> Json.Json:
  match mod:
    case Some{Json.Str{text}}: local(text, member, alias ++ ".", name)
    case _: local(source, name, "", name)

def resolve(parts: String & String, +name: String, +input: Json.Json) -> Json.Json:
  (+alias, +member) = parts
  +qualified = Bool.not(String.is_empty(member))
  Lex.select(Json.Json, qualified && Doc.contains(Doc.items(Doc.get(input, "modelAliases")), alias),
    _ => model(Json.field(Doc.get(input, "models"), member), name),
    _ => declared(Text.choose(Maybe<&2, Json.Json>, qualified, Json.field(Doc.get(input, "modules"), alias), None{}),
      get(input, "syntax"), name, alias, member))

def records(xs: List<&2, Json.Json>, +input: Json.Json) -> Fields:
  match xs:
    case Nil{}: []
    case Json.Str{+name} <> rest: (name, resolve(Text.split_first(name, '.'), name, input)) <> records(rest, input)
    case _ <> rest: records(rest, input)

type Imports is Data:
  Imports{sessions: List<&2, Json.Json>, controllers: Fields}

def contexts(xs: Fields, +sql: String, +controller: String, +sessions: List<&2, Json.Json>, controllers: Fields) -> Imports:
  match xs:
    case Nil{}: Imports{List.reverse(&2, Json.Json, sessions), controllers}
    case (+alias, Json.Str{+path}) <> rest:
      +fields = controllers
      contexts(rest, sql, controller, Text.choose(List<&2, Json.Json>, String.eq(sql, path), Json.Str{alias ++ ".Session"} <> sessions, sessions),
        Text.choose(Fields, String.eq(controller, path), (alias ++ ".Config", Json.Str{alias ++ ".database"}) <>
          (alias ++ ".Context", Json.Str{alias ++ ".context_database"}) <> (alias ++ ".SignedIn", Json.Str{alias ++ ".signed_in_database"}) <> fields, fields))
    case _ <> rest: contexts(rest, sql, controller, sessions, controllers)

def imports(value: Json.Json, +root: String) -> Imports:
  match value:
    case Json.Obj{xs}: contexts(xs, root ++ "/libs/sql/Sql.bend", root ++ "/src/Bwf/Controller.bend", [], [])
    case _: Imports{[], []}

def header(+directory: String, path: String, alias: String) -> String:
  "\nimport " ++ Paths.relative(directory, path) ++ " as " ++ alias

def headers(+directory: String, +libs: String) -> String:
  "import Base" ++ header(directory, libs ++ "/sql/Sql.bend", "Sql") ++ header(directory, libs ++ "/http/Text.bend", "Text") ++
    header(directory, libs ++ "/postgres_runtime/Postgres.bend", "Pg") ++ header(directory, libs ++ "/json/Json.bend", "Json")

def context(groups: Imports, +data: Json.Json, name: String) -> Lower.Context:
  Imports{sessions, controllers} = groups
  +syntax = get(data, "syntax")
  Lower.Context{get(data, "path"), name, get(data, "source"), syntax, D.functions(Lex.Cursor{syntax, 0n}, []), sessions,
    Json.Obj{controllers}, Json.Obj{records(Doc.items(Doc.get(data, "records")), data)}}

def write(output: Reply, target: String) -> IO(Reply):
  match output:
    case Done{Json.Arr{lowered <> Json.Str{code} <> positions <> Nil{}}}:
      do IO<Reply>:
        Host.write(target, code)
        return Done{Json.Arr{[lowered, positions]}}
    case Fail{error}: IO.pure(Reply, Fail{error})
    case _: IO.pure(Reply, Fail{(1, "Invalid TypedSQL module output")})

def stage(+input: Json.Json, compile: Lower.Context -> Lower.Step -> IO(Reply)) -> IO(Reply):
  +path = get(input, "path")
  +directory = get(input, "directory")
  do IO<Reply>:
    short : String <- Hash.digest(path, 12n)
    +module : String = "BwfSql_" ++ short
    +file : String = directory ++ "/" ++ module ++ ".bend"
    exists : Bool <- Host.is_file(file)
    Lex.select(IO(Reply), exists, _ => IO.pure(Reply, Fail{(2, path ++ ": internal SQL module conflicts with " ++ module ++ ".bend")}), _ =>
      do IO<Reply>:
        +ctx : Lower.Context = context(imports(Doc.get(input, "aliases"), get(input, "root")), input, module)
        output : Reply <- compile(ctx, Lower.start(ctx, Json.Obj{[("imports", Json.Str{headers(directory, get(input, "libs"))})]}))
        write(output, file))
