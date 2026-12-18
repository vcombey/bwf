import Base
import ./Postgres.bend as Pg
import ./Codecs.bend as Codecs
import ./Decode.bend as Decode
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
  Field{label: String, identifier: String, kind: String, decoder: String}

def kind(item: Codecs.Codec) -> String:
  match item:
    case Codecs.Codec{kind, _, _, _, _}: kind

def json_null_flag(item: Codecs.Codec) -> String:
  Codecs.Codec{name,_,ctor,_,_} = item
  Text.choose(String, String.eq(name, "Json.Json") || String.starts_with(ctor,"#j"), "True{}", "False{}")

def wire_kind(kind: String) -> String:
  match kind:
    case "Bool": "Refresh.BoolCell{}"
    case "Sql.Integer": "Refresh.NumericCell{}"
    case "Sql.Decimal": "Refresh.NumericCell{}"
    case "Json.Json": "Refresh.JsonCell{}"
    case _: "Refresh.TextCell{}"

def json_decoder(item: Codecs.Codec) -> String:
  match item:
    case Codecs.Codec{+name, template, +ctor, _, None{}}:
      "Refresh.scalar(" ++ name ++ ", " ++ Text.choose(String,String.starts_with(ctor,"#i"),"Refresh.NumericCell{}",
        Text.choose(String,String.starts_with(ctor,"#b"),"Refresh.BoolCell{}",Text.choose(String,String.starts_with(ctor,"#j"),"Refresh.JsonCell{}",wire_kind(name)))) ++ ", cell => " ++ Decode.scalar_body(template) ++ ", v)"
    case Codecs.Codec{_, _, _, _, Some{+inner}}:
      "Refresh.array(~" ++ kind(inner) ++ ", ~(v => " ++ json_decoder(inner) ++ "), " ++ json_null_flag(inner) ++ ", v)"

def field_result(answer: Codecs.Outcome, +label: String, nullable: String, qualified: String) -> Outcome(Field):
  match answer:
    case Done{+item}:
      +optional = String.eq(nullable, "t")
      +decode = json_decoder(item)
      Done{Field{label, Names.identifier(label), Encode.field(kind(item), optional),
        Text.choose(String, optional, "Refresh.nullable(" ++ kind(item) ++ ", v => " ++ decode ++ ", " ++ json_null_flag(item) ++ ", v)", decode)}}
    case Fail{(code, error)}: Fail{(code, "Gen/Db.bend: " ++ qualified ++ "." ++ Codecs.identifier(label) ++ ": " ++ error)}

def invalid_catalog(-A: Type) -> IO(Outcome(A)):
  do IO<Outcome(A)>:
    return Fail{(2, "Unexpected PostgreSQL model catalog response")}

def field(bindings: Json.Json, +table_oid: U32, oid: Result<&2, &2, String, U32>, attribute: Result<&2, &2, String, U32>,
          label: String, nullable: String, qualified: String) -> IO(Outcome(Field)):
  match oid attribute:
    case Done{type_oid} Done{position}:
      do IO<Outcome(Field)>:
        codec : Codecs.Outcome <- Codecs.bound(bindings, "", type_oid, table_oid, position)
        return field_result(codec, label, nullable, qualified)
    case _ _: invalid_catalog(Field)

@unsafe
def fields(+bindings: Json.Json, rows: Pg.Rows, +table_oid: U32, +qualified: String) -> IO(Outcome(List<&2, Field>)):
  match rows:
    case Nil{}:
      do IO<Outcome(List<&2, Field>)>:
        return Done{[]}
    case (Some{label} <> Some{oid} <> Some{attribute} <> Some{is_nullable} <> Nil{}) <> rest:
      do IO<Outcome(List<&2, Field>)>:
        column : Outcome(Field) <- field(bindings, table_oid, Url.parse_u32(oid), Url.parse_u32(attribute), label, is_nullable, qualified)
        checking(Field, List<&2, Field>, column, item =>
          do IO<Outcome(List<&2, Field>)>:
            tail : Outcome(List<&2, Field>) <- fields(bindings, rest, table_oid, qualified)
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

def fields_for(bindings: Json.Json, parsed: Result<&2, &2, String, U32>, qualified: String) -> IO(Outcome(List<&2, Field>)):
  match parsed:
    case Fail{_}: invalid_catalog(List<&2, Field>)
    case Done{+oid}:
      do IO<Outcome(List<&2, Field>)>:
        result : Outcome(Pg.Rows) <- Pg.query(model_columns(U32.show(oid)))
        checking(Pg.Rows, List<&2, Field>, result, rows => fields(bindings, rows, oid, qualified))

def signatures(columns: List<&2, Field>) -> List<&2, String>:
  match columns:
    case Nil{}: []
    case Field{_, identifier, kind, _} <> rest: (identifier ++ ": " ++ kind) <> signatures(rest)

def labels(columns: List<&2, Field>) -> List<&2, Json.Json>:
  match columns:
    case Nil{}: []
    case Field{label, _, _, _} <> rest: Json.Str{label} <> labels(rest)

def pattern(+count: Nat, +position: Nat) -> List<&2, String>:
  match count:
    case 0n: []
    case 1n+remaining:
      Text.choose(String, Nat.is_eq(position, Nat.sub(count, 1n)), "value", "_") <> pattern(remaining, position)

def accessors(+name: String, columns: List<&2, Field>, +remaining: Nat, +size: Nat) -> String:
  match columns:
    case Nil{}: ""
    case Field{_, member, kind, _} <> rest:
      "def " ++ name ++ "." ++ member ++ "(row: " ++ name ++ ") -> " ++ kind ++ ":\n  " ++
      name ++ "{" ++ String.join(pattern(size, remaining), ", ") ++ "} = row\n  value\n\n" ++
      accessors(name, rest, Nat.sub(remaining, 1n), size)

type Model is Data:
  Model{name: String, qualified: String, table: String, labels: List<&2, Json.Json>, source: String}

def read_fields(columns: List<&2, Field>, +variables: List<&2, String>, +name: String, +index: U32) -> String:
  match columns:
    case Nil{}: "    return " ++ name ++ "{" ++ String.join(List.reverse(&2, String, variables), ", ") ++ "}\n\n"
    case Field{label, _, kind, decoder} <> rest:
      +var = "v" ++ U32.show(index)
      "    v : Json.Json <- Json.field(row, " ++ Codecs.literal(label) ++ ")\n    " ++ var ++ " : " ++ kind ++ " <- " ++ decoder ++ "\n" ++
        read_fields(rest, var <> variables, name, U32.add(index, 1))

def model(+name: String, qualified: String, table: String, +columns: List<&2, Field>) -> Model:
  +size = List.length(&2, Field, columns)
  Model{name, qualified, table, labels(columns),
    "type " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ String.join(signatures(columns), ", ") ++ "}\n\n" ++
    accessors(name, columns, Nat.sub(size, 1n), size) ++
    "def decode_refresh_" ++ name ++ "(value: Json.Json) -> Maybe<&2, " ++ name ++ ">:\n  +row = value\n  do Maybe<&2, " ++ name ++ ">:\n" ++ read_fields(columns, [], name, 0)}

def origin(+name: String, models: List<&2, Model>) -> Maybe<&2, String>:
  match models:
    case Nil{}: None{}
    case Model{other, qualified, _, _, _} <> rest:
      Text.choose(Maybe<&2, String>, String.eq(name, other), Some{qualified}, origin(name, rest))

def render_source(models: List<&2, Model>) -> String:
  match models:
    case Nil{}: ""
    case Model{_, _, _, _, +source} <> Nil{}: String.take(source, Nat.sub(String.length(source), 1n))
    case Model{_, _, _, _, source} <> tail: source ++ render_source(tail)

def render_labels(models: List<&2, Model>) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match models:
    case Nil{}: []
    case Model{name, _, _, labels, _} <> tail: (name, Json.Arr{labels}) <> render_labels(tail)

def branch(mode: U32, +tag: String, +name: String, +wire: String) -> String:
  match mode:
    case 0: "  " ++ tag
    case 1: "    case " ++ tag ++ ": " ++ name
    case 2: "    case " ++ tag ++ ": " ++ wire
    case 3: "    case " ++ tag ++ ": Refresh.changes(~" ++ name ++ ", ~decode_refresh_" ++ name ++ ", " ++ wire ++ ")"
    case 4: "type change_type." ++ name ++ " is Data:\n  change." ++ name ++ "{operation: Refresh.Change<" ++ wire ++ ", " ++ name ++ ">}\n"
    case 5: "    case " ++ tag ++ ": change_type." ++ name
    case _: "    case " ++ tag ++ ": Maybe.map(&2, Refresh.Change<" ++ wire ++ ", " ++ name ++ ">, change_type." ++ name ++ ", op => change." ++ name ++ "{op}, Refresh.decode_change(~" ++ name ++ ", ~decode_refresh_" ++ name ++ ", " ++ wire ++ ", event))"

def branches(models: List<&2, Model>, +mode: U32) -> String:
  match models:
    case Nil{}: ""
    case Model{+name, _, +table, _, _} <> rest:
      +tag = "table." ++ name ++ "{}"
      +wire = Codecs.literal(table)
      branch(mode, tag, name, wire) ++ "\n" ++ branches(rest, mode)

def mapping(+models: List<&2, Model>) -> String:
  "type table_type is Data:\n" ++ branches(models, 0) ++
  "\ndef row_type(table: table_type) -> Data:\n  match table:\n" ++ branches(models, 1) ++
  "\ndef table_name(table: table_type) -> String:\n  match table:\n" ++ branches(models, 2) ++
  "\ndef change_list(table: table_type) -> Data:\n  List<&2, Refresh.Change<table_name(table), row_type(table)>>\n" ++
  "\ndef changes(table: table_type) -> Refresh.Batch<change_list(table)>:\n  match table:\n" ++ branches(models, 3) ++
  "\ndef any_change(~table: table_type, ~Key: Data, ~relevant: Key -> row_type(table) -> Bool, key: Key, changes: change_list(table)) -> Bool:\n" ++
  "  Refresh.any_change(~row_type(table), ~Key, ~relevant, table_name(table), key, changes)\n" ++
  "\ndef touches(~table: table_type, ~Key: Data, ~relevant: Key -> row_type(table) -> Bool, key: Key, op: Refresh.Change<table_name(table), row_type(table)>) -> Bool:\n" ++
  "  Refresh.touches(~row_type(table), ~Key, ~relevant, table_name(table), key, op)\n" ++
  "\n" ++ branches(models, 4) ++
  "def table_change(table: table_type) -> Data:\n  match table:\n" ++ branches(models, 5) ++
  "\ndef decode_table(table: table_type, event: Json.Json) -> Maybe<&2, table_change(table)>:\n  match table:\n" ++ branches(models, 6) ++
  "\ndef row_change(tables: List<&2, table_type>) -> Data:\n  Refresh.selection(~table_type, ~table_change, tables)\n" ++
  "\ndef decode_event(tables: List<&2, table_type>, value: Json.Json) -> Maybe<&2, row_change(tables)>:\n  +event = value\n  do Maybe<&2, row_change(tables)>:\n    field : Json.Json <- Json.field(event, \"table\")\n    name : String <- Refresh.maybe_value(String, Json.string(field))\n    Refresh.decode_selection(~table_type, ~table_change, ~table_name, ~decode_table, tables, name, event)\n" ++
  "\ndef watch(tables: List<&2, table_type>, should_refresh: List<&2, row_change(tables)> -> Bool) -> Refresh.Filter:\n  Refresh.watch(~table_type, ~row_change, ~table_name, ~decode_event, tables, should_refresh)\n" ++
  "\ndef watch_lists(tables: List<&2, table_type>, should_refresh: Refresh.list_predicate(~table_type, ~change_list, tables)) -> Refresh.Filter:\n  Refresh.watch_lists(~table_type, ~change_list, ~changes, ~table_name, tables, should_refresh)\n"

def render(+models: List<&2, Model>) -> Json.Json:
  +header : String = "import Base\nimport bend-web-framework@0.1.2.0/Sql.bend as Sql\nimport bend-web-framework@0.1.2.0/Json.bend as Json\nimport bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh\n"
  source = Text.choose(String, List.is_empty(&2, Model, models), header, header ++ "\n" ++ render_source(models) ++ "\n" ++ mapping(models))
  Json.Arr{[Json.Str{source}, Json.Obj{render_labels(models)}]}

@unsafe
def collect(bindings: Json.Json, rows: Pg.Rows, +models: List<&2, Model>) -> IO(Outcome(Json.Json)):
  match rows:
    case Nil{}:
      do IO<Outcome(Json.Json)>:
        return Done{render(List.reverse(&2, Model, models))}
    case (Some{+schema} <> Some{+table} <> Some{oid} <> Some{key} <> Nil{}) <> rest:
      +name = Models.name(schema, table)
      +qualified = Codecs.identifier(schema) ++ "." ++ Codecs.identifier(table)
      add(bindings, origin(name, models), name, qualified, key, oid, rest, models)
    case _: invalid_catalog(Json.Json)

def add(+bindings: Json.Json, collision: Maybe<&2, String>, +name: String, +qualified: String, table: String, oid: String,
        remaining: Pg.Rows, models: List<&2, Model>) -> IO(Outcome(Json.Json)):
  match collision:
    case Some{other}:
      do IO<Outcome(Json.Json)>:
        return Fail{(2, "Gen/Db.bend model name collision: " ++ qualified ++
      " and " ++ other ++ " both map to " ++ name)}
    case None{}:
      do IO<Outcome(Json.Json)>:
        result : Outcome(List<&2, Field>) <- fields_for(bindings, Url.parse_u32(oid), qualified)
        checking(List<&2, Field>, Json.Json, result, loaded => collect(bindings, remaining, model(name, qualified, table, loaded) <> models))

def tables() -> String:
      "select n.nspname, c.relname, c.oid, case when n.nspname='public' then quote_ident(c.relname) else format('%I.%I',n.nspname,c.relname) end from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid = c.relnamespace " ++
      "where c.relkind in ('r', 'p') and n.nspname !~ '^pg_' and n.nspname not in ('information_schema', 'bwf_runtime') " ++
      "and (n.nspname, c.relname) <> ('public', 'bwf_migrations') " ++
      "and not exists (select from pg_catalog.pg_depend d where d.classid = 'pg_catalog.pg_class'::regclass " ++
      "and d.objid = c.oid and d.deptype = 'e')"

def generate(bindings: Json.Json) -> IO(Outcome(Json.Json)):
  do IO<Outcome(Json.Json)>:
    result : Outcome(Pg.Rows) <- Pg.query(
      tables() ++ " order by n.nspname, c.relname")
    checking(Pg.Rows, Json.Json, result, rows => collect(bindings, rows, []))

# Native column types reuse the PostgreSQL decoder and encoder for the
# underlying value. A foreign key shares its target's declaration.
def native_type(+name: String, codec: Codecs.Codec) -> String:
  match codec:
    case Codecs.Codec{_,_,_,_,Some{inner}}: native_type(name,inner)
    case Codecs.Codec{"Json.Json",_,_,_,None{}}:
      "type " ++ name ++ " is Data:\n  " ++ name ++ "{value: Sql.JsonText}\n\n" ++
      "def encode_" ++ name ++ "(item: " ++ name ++ ") -> String:\n  " ++ name ++ "{Sql.JsonText{raw, _}} = item\n  raw\n\n" ++
      "def make_" ++ name ++ "(value: Json.Json) -> " ++ Decode.outcome(name) ++ ":\n  do " ++ Decode.outcome(name) ++ ":\n" ++
      "    text : Sql.JsonText <- Sql.json_parameter(value)\n    return " ++ name ++ "{text}\n\n" ++
      Decode.field_header("db_cell_" ++ name,name) ++ "  do " ++ Decode.outcome(name) ++ ":\n" ++
      "    raw : String <- Sql.text_cell(cell)\n    text : Sql.JsonText <- Sql.json_text(raw)\n    return " ++ name ++ "{text}\n\n"
    case Codecs.Codec{+base,decode,ctor,_,None{}}:
      encode = Encode.unwrap(base,ctor)
      "type " ++ name ++ " is Data:\n  " ++ name ++ "{value: " ++ base ++ "}\n\n" ++
      "def encode_" ++ name ++ "(item: " ++ name ++ ") -> String:\n  " ++ name ++ "{parameter} = item\n" ++ encode ++ "\n\n" ++
      Decode.field_header("db_cell_" ++ name,name) ++ "  do " ++ Decode.outcome(name) ++ ":\n    value : " ++ base ++ " <- " ++
        Decode.scalar_body(decode) ++ "\n    return " ++ name ++ "{value}\n\n"

def prepend_types(source: String, result: Outcome(Json.Json)) -> Outcome(Json.Json):
  match result:
    case Done{Json.Arr{Json.Str{code} <> tail}}: Done{Json.Arr{Json.Str{source ++ code} <> tail}}
    case _: result

@unsafe
def shared(bindings: Json.Json, types: List<&2, Json.Json>) -> IO(Outcome(Json.Json)):
  match types:
    case Nil{}: generate(bindings)
    case Json.Arr{Json.Str{name} <> Json.Str{oid} <> Nil{}} <> rest:
      do IO<Outcome(Json.Json)>:
        item : Codecs.Outcome <- Codecs.codec(Result.default(&2,&2,String,U32,Url.parse_u32(oid),0),None{})
        checking(Codecs.Codec,Json.Json,item,codec =>
          do IO<Outcome(Json.Json)>:
            result : Outcome(Json.Json) <- shared(bindings,rest)
            return prepend_types(native_type(name,codec),result))
    case _: invalid_catalog(Json.Json)

def describe(rows: Pg.Rows) -> List<&2, Json.Json>:
  match rows:
    case (Some{schema} <> Some{+table} <> Some{oid} <> Some{label} <> Some{+column} <> Some{key} <>
          Some{kind} <> Some{size} <> Some{primary} <> Some{foreign} <> Some{checks} <> Some{labels} <> Nil{}) <> rest:
      +model = Models.name(schema, table)
      +member = Names.first_upper(Names.identifier(Models.camel(column)))
      +name = Text.choose(String, String.starts_with(member, model), member, model ++ member)
      Json.Arr{[Json.Str{model},Json.Str{name},Json.Str{label},Json.Str{column},Json.Str{oid ++ "." ++ key},
        Json.Str{kind},Json.Str{size},Json.Str{primary},Json.Str{foreign},Json.Str{checks},Json.Str{labels}]} <> describe(rest)
    case _: []

def schema() -> IO(Outcome(Json.Json)):
  do IO<Outcome(Json.Json)>:
    result : Outcome(Pg.Rows) <- Pg.query(
      "with models(ns,rel,id,label) as (" ++ tables() ++ ") " ++
      "select m.ns, m.rel, m.id, case when m.ns='public' then m.rel::text else m.ns::text||'.'||m.rel::text end, a.attname, a.attnum, a.atttypid, a.atttypmod, " ++
      "exists (select from pg_catalog.pg_constraint k where k.conrelid=m.id and k.contype='p' and k.conkey=array[a.attnum]), " ++
      "coalesce((select string_agg(distinct k.confrelid::text || '.' || k.confkey[1]::text, ',') " ++
      "from pg_catalog.pg_constraint k where k.conrelid=m.id and k.contype='f' and k.convalidated and k.conkey=array[a.attnum]), ''), " ++
      "coalesce((select json_agg(pg_catalog.pg_get_expr(k.conbin,k.conrelid) order by k.oid)::text " ++
      "from pg_catalog.pg_constraint k where k.conrelid=m.id and k.contype='c' and k.convalidated " ++
      "and k.conkey=array[a.attnum] and not k.connoinherit), '[]'), " ++
      "coalesce((select json_agg(e.enumlabel order by e.enumsortorder)::text from pg_catalog.pg_enum e " ++
      "where e.enumtypid=a.atttypid), '[]') " ++
      "from models m join pg_catalog.pg_attribute a on a.attrelid=m.id where a.attnum>0 and not a.attisdropped " ++
      "order by m.ns, m.rel, a.attnum")
    checking(Pg.Rows, Json.Json, result, rows => do IO<Outcome(Json.Json)>: return Done{Json.Arr{describe(rows)}})
