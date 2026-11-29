import Base
import ./Postgres.bend as Pg
import ./Codecs.bend as Codecs
import ./Encode.bend as Encode
import ./ModelNames.bend as Models
import ../Tooling/Names.bend as Names
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

def Outcome(-A: Type) -> Type:
  Result<&1, &1, U32 & String, A>

def checking(-A: Type, -B: Type, result: Outcome(A), next: A -> IO(Outcome(B))) -> IO(Outcome(B)):
  match result:
    case Done{value}: next(value)
    case Fail{failure}:
      do IO<Outcome(B)>:
        return Fail{failure}

type Field is Data:
  Field{label: String, identifier: String, kind: String}

def kind(item: Codecs.Codec) -> String:
  match item:
    case Codecs.Codec{kind, _, _, _, _}: kind

def field_result(answer: Codecs.Outcome, +label: String, nullable: String, qualified: String) -> Outcome(Field):
  match answer:
    case Done{item}: Done{Field{label, Names.identifier(label), Encode.field(kind(item), String.eq(nullable, "t"))}}
    case Fail{(code, error)}: Fail{(code, "Bwf.Db: " ++ qualified ++ "." ++ Codecs.identifier(label) ++ ": " ++ error)}

def invalid_catalog(-A: Type) -> IO(Outcome(A)):
  do IO<Outcome(A)>:
    return Fail{(2, "Unexpected PostgreSQL model catalog response")}

def field(+table_oid: U32, oid: Result<&2, &2, String, U32>, attribute: Result<&2, &2, String, U32>,
          label: String, nullable: String, qualified: String) -> IO(Outcome(Field)):
  match oid attribute:
    case Done{type_oid} Done{position}:
      do IO<Outcome(Field)>:
        codec : Codecs.Outcome <- Codecs.column(type_oid, table_oid, position)
        return field_result(codec, label, nullable, qualified)
    case _ _: invalid_catalog(Field)

@unsafe
def fields(rows: Pg.Rows, +table_oid: U32, +qualified: String) -> IO(Outcome(List<&2, Field>)):
  match rows:
    case Nil{}:
      do IO<Outcome(List<&2, Field>)>:
        return Done{[]}
    case (Some{label} <> Some{oid} <> Some{attribute} <> Some{is_nullable} <> Nil{}) <> rest:
      do IO<Outcome(List<&2, Field>)>:
        column : Outcome(Field) <- field(table_oid, Url.parse_u32(oid), Url.parse_u32(attribute), label, is_nullable, qualified)
        checking(Field, List<&2, Field>, column, item =>
          do IO<Outcome(List<&2, Field>)>:
            tail : Outcome(List<&2, Field>) <- fields(rest, table_oid, qualified)
            return prepend(item, tail))
    case _: invalid_catalog(List<&2, Field>)

def prepend(field: Field, result: Outcome(List<&2, Field>)) -> Outcome(List<&2, Field>):
  match result:
    case Done{tail}: Done{field <> tail}
    case Fail{failure}: Fail{failure}

def model_columns(oid: String) -> String:
  "select a.attname, a.atttypid, a.attnum, not (a.attnotnull and not exists (" ++
  "select 1 from pg_catalog.pg_constraint n where n.conrelid = a.attrelid and n.contype = 'n' " ++
  "and not n.convalidated and n.conkey = array[a.attnum]) and (c.relkind = 'p' or not exists (" ++
  "select 1 from pg_catalog.pg_inherits i where i.inhparent = c.oid))) " ++
  "from pg_catalog.pg_attribute a join pg_catalog.pg_class c on c.oid = a.attrelid " ++
  "where a.attrelid = " ++ oid ++ " and a.attnum > 0 and not a.attisdropped order by a.attnum"

def fields_for(parsed: Result<&2, &2, String, U32>, qualified: String) -> IO(Outcome(List<&2, Field>)):
  match parsed:
    case Fail{_}: invalid_catalog(List<&2, Field>)
    case Done{+oid}:
      do IO<Outcome(List<&2, Field>)>:
        result : Outcome(Pg.Rows) <- Pg.query(model_columns(U32.show(oid)))
        checking(Pg.Rows, List<&2, Field>, result, rows => fields(rows, oid, qualified))

def signatures(columns: List<&2, Field>) -> List<&2, String>:
  match columns:
    case Nil{}: []
    case Field{_, identifier, kind} <> rest: (identifier ++ ": " ++ kind) <> signatures(rest)

def labels(columns: List<&2, Field>) -> List<&2, Json.Json>:
  match columns:
    case Nil{}: []
    case Field{label, _, _} <> rest: Json.Str{label} <> labels(rest)

def pattern(+count: Nat, +position: Nat) -> List<&2, String>:
  match count:
    case 0n: []
    case 1n+remaining:
      Text.choose(String, Nat.is_eq(position, Nat.sub(count, 1n)), "value", "_") <> pattern(remaining, position)

def accessors(+name: String, columns: List<&2, Field>, +remaining: Nat, +size: Nat) -> String:
  match columns:
    case Nil{}: ""
    case Field{_, member, kind} <> rest:
      "def " ++ name ++ "." ++ member ++ "(row: " ++ name ++ ") -> " ++ kind ++ ":\n  " ++
      name ++ "{" ++ String.join(pattern(size, remaining), ", ") ++ "} = row\n  value\n\n" ++
      accessors(name, rest, Nat.sub(remaining, 1n), size)

type Model is Data:
  Model{name: String, qualified: String, labels: List<&2, Json.Json>, source: String}

def model(+name: String, qualified: String, +columns: List<&2, Field>) -> Model:
  +size = List.length(&2, Field, columns)
  Model{name, qualified, labels(columns),
    "type " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ String.join(signatures(columns), ", ") ++ "}\n\n" ++
    accessors(name, columns, Nat.sub(size, 1n), size)}

def origin(+name: String, models: List<&2, Model>) -> Maybe<&2, String>:
  match models:
    case Nil{}: None{}
    case Model{other, qualified, _, _} <> rest:
      Text.choose(Maybe<&2, String>, String.eq(name, other), Some{qualified}, origin(name, rest))

def render_source(models: List<&2, Model>) -> String:
  match models:
    case Nil{}: ""
    case Model{_, _, _, +source} <> Nil{}: String.take(source, Nat.sub(String.length(source), 1n))
    case Model{_, _, _, source} <> tail: source ++ render_source(tail)

def render_labels(models: List<&2, Model>) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match models:
    case Nil{}: []
    case Model{name, _, labels, _} <> tail: (name, Json.Arr{labels}) <> render_labels(tail)

def render(+models: List<&2, Model>) -> Json.Json:
  +header : String = "import Base\nimport ./Sql.bend as Sql\nimport ../json/Json.bend as Json\n"
  source = Text.choose(String, List.is_empty(&2, Model, models), header, header ++ "\n" ++ render_source(models))
  Json.Arr{[Json.Str{source}, Json.Obj{render_labels(models)}]}

@unsafe
def collect(rows: Pg.Rows, +models: List<&2, Model>) -> IO(Outcome(Json.Json)):
  match rows:
    case Nil{}:
      do IO<Outcome(Json.Json)>:
        return Done{render(List.reverse(&2, Model, models))}
    case (Some{+schema} <> Some{+table} <> Some{oid} <> Nil{}) <> rest:
      +name = Models.name(schema, table)
      +qualified = Codecs.identifier(schema) ++ "." ++ Codecs.identifier(table)
      add(origin(name, models), name, qualified, oid, rest, models)
    case _: invalid_catalog(Json.Json)

def add(collision: Maybe<&2, String>, +name: String, +qualified: String, oid: String,
        remaining: Pg.Rows, models: List<&2, Model>) -> IO(Outcome(Json.Json)):
  match collision:
    case Some{other}:
      do IO<Outcome(Json.Json)>:
        return Fail{(2, "Bwf.Db model name collision: " ++ qualified ++
      " and " ++ other ++ " both map to " ++ name)}
    case None{}:
      do IO<Outcome(Json.Json)>:
        result : Outcome(List<&2, Field>) <- fields_for(Url.parse_u32(oid), qualified)
        checking(List<&2, Field>, Json.Json, result, loaded => collect(remaining, model(name, qualified, loaded) <> models))

def generate() -> IO(Outcome(Json.Json)):
  do IO<Outcome(Json.Json)>:
    result : Outcome(Pg.Rows) <- Pg.query(
      "select n.nspname, c.relname, c.oid from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid = c.relnamespace " ++
      "where c.relkind in ('r', 'p') and n.nspname !~ '^pg_' and n.nspname not in ('information_schema', 'bwf_runtime') " ++
      "and (n.nspname, c.relname) <> ('public', 'bwf_migrations') " ++
      "and not exists (select from pg_catalog.pg_depend d where d.classid = 'pg_catalog.pg_class'::regclass " ++
      "and d.objid = c.oid and d.deptype = 'e') order by n.nspname, c.relname")
    checking(Pg.Rows, Json.Json, result, rows => collect(rows, []))
