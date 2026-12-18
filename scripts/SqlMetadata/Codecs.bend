import Base
import ./Postgres.bend as Pg
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

type Codec is Data:
  Codec{kind: String, decode: String, constructor: String, sql_type: String, element: Maybe<&2, Codec>}

def Outcome() -> Type:
  Result<&1, &1, U32 & String, Codec>

def escape_identifier(name: String) -> String:
  match name:
    case SNil{}: ""
    case SCon{'"', tail}: "\"\"" ++ escape_identifier(tail)
    case SCon{head, tail}: SCon{head, escape_identifier(tail)}

def identifier(name: String) -> String:
  "\"" ++ escape_identifier(name) ++ "\""

def literal_chars(value: String) -> String:
  match value:
    case SNil{}: ""
    case SCon{'\n', tail}: "\\n" ++ literal_chars(tail)
    case SCon{'\r', tail}: "\\r" ++ literal_chars(tail)
    case SCon{'\t', tail}: "\\t" ++ literal_chars(tail)
    case SCon{+c, tail}:
      +code = Char.to_u32(c)
      escaped = Text.choose(String, U32.is_eq(code, 8), "\\b",
        Text.choose(String, U32.is_eq(code, 12), "\\f",
          Text.choose(String, U32.is_lt(code, 32), String.to_lower(Json.escape_char(c)), Json.escape_char(c))))
      escaped ++ literal_chars(tail)

def literal(value: String) -> String:
  "\"" ++ literal_chars(value) ++ "\""

def scalar(kind: String, decoder: String, constructor: String) -> Codec:
  Codec{kind, "Sql." ++ decoder ++ "(CELL)", constructor, "", None{}}

# A shared codec keeps the nominal type up to the SQL wire boundary.
def shared(+prefix: String, +name: String, +oid: U32) -> Codec:
  +numeric = U32.is_eq(oid,20) || U32.is_eq(oid,21) || U32.is_eq(oid,23)
  Codec{prefix ++ name, prefix ++ "db_cell_" ++ name ++ "(CELL)",
    Text.choose(String,numeric,"#i",Text.choose(String,U32.is_eq(oid,16),"#b","#s")) ++ prefix ++ "encode_" ++ name, "", None{}}

def nominal(+label: String) -> Codec:
  +quoted = literal(label)
  Codec{"Sql.Id<" ++ quoted ++ ">", "Sql.id_cell(" ++ quoted ++ ", CELL)", "Id", "", None{}}

def enumeration(+label: String, sql_type: String) -> Codec:
  +quoted = literal(label)
  Codec{"Sql.Enum<" ++ quoted ++ ">", "Sql.enum_cell(" ++ quoted ++ ", CELL)", "Enum", sql_type, None{}}

def ordinary(oid: U32, id: Maybe<&2, String>) -> Maybe<&2, Codec>:
  match oid id:
    case 16 _: Some{scalar("Bool", "boolean_cell", "")}
    case 17 _: Some{scalar("Sql.Bytes", "bytes_cell", "Bytes")}
    case 20 _: Some{scalar("Sql.Integer", "integer_cell", "Integer")}
    case 21 _: Some{scalar("Sql.Integer", "integer_cell", "Integer")}
    case 23 _: Some{scalar("Sql.Integer", "integer_cell", "Integer")}
    case 25 _: Some{scalar("String", "text_cell", "")}
    case 114 _: Some{scalar("Json.Json", "json_cell", "")}
    case 700 _: Some{scalar("Sql.Decimal", "decimal_cell", "Decimal")}
    case 701 _: Some{scalar("Sql.Decimal", "decimal_cell", "Decimal")}
    case 1042 _: Some{scalar("String", "text_cell", "")}
    case 1043 _: Some{scalar("String", "text_cell", "")}
    case 1082 _: Some{scalar("Sql.Timestamp", "timestamp_cell", "Timestamp")}
    case 1114 _: Some{scalar("Sql.Timestamp", "timestamp_cell", "Timestamp")}
    case 1184 _: Some{scalar("Sql.Timestamp", "timestamp_cell", "Timestamp")}
    case 1700 _: Some{scalar("Sql.Decimal", "decimal_cell", "Decimal")}
    case 2950 Some{label}: Some{nominal(label)}
    case 2950 None{}: Some{scalar("Sql.Uuid", "uuid_cell", "Uuid")}
    case 3802 _: Some{scalar("Json.Json", "json_cell", "")}
    case _ _: None{}

def basic(+oid: U32, +id: Maybe<&2, String>) -> Maybe<&2, Codec>:
  match id:
    case Some{SCon{'.',name}}:
      Text.choose(Maybe<&2,Codec>,List.contains(~U32,~U32.is_eq,[16,20,21,23,25,1042,1043,2950],oid),
        Some{shared("Gen.",name,oid)},None{})
    case _: ordinary(oid,id)

def missing(oid: U32) -> Outcome:
  Fail{(2, "Unsupported PostgreSQL type OID " ++ U32.show(oid))}

def array(result: Outcome, sql_type: String) -> Outcome:
  match result:
    case Fail{failure}: Fail{failure}
    case Done{+element}:
      Codec{kind, _, _, _, _} = element
      Done{Codec{"List<&2, Maybe<&2, " ++ kind ++ ">>", "", "", sql_type, Some{element}}}

# Arrays preserve the column identity on each element, including in ANY
# and ARRAY expressions. The outer list and element nullability stay visible.
def native(+prefix: String, +name: String, raw: Outcome) -> Outcome:
  match raw:
    case Fail{error}: Fail{error}
    case Done{Codec{_,_,_,sql_type,Some{inner}}}: array(native(prefix,name,Done{inner}),sql_type)
    case Done{Codec{+kind,_,_,sql_type,None{}}}:
      +label = prefix ++ name
      wire = Text.choose(String,String.eq(kind,"Json.Json"),"#j",
        Text.choose(String,String.eq(kind,"Bool"),"#b",
          Text.choose(String,String.eq(kind,"Sql.Decimal") || String.eq(kind,"Sql.Integer"),"#i","#s")))
      Done{Codec{label,prefix ++ "db_cell_" ++ name ++ "(CELL)",wire ++ prefix ++ "encode_" ++ name,sql_type,None{}}}

@unsafe
def codec(+oid: U32, +id: Maybe<&2, String>) -> IO(Outcome):
  match id:
    case Some{SCon{'.',SCon{'@',name}}}:
      do IO<Outcome>:
        raw : Outcome <- codec_from(ordinary(oid,None{}),oid,None{})
        return native("Gen.",name,raw)
    case _: codec_from(basic(oid, id), oid, id)

@unsafe
def codec_from(known: Maybe<&2, Codec>, +oid: U32, id: Maybe<&2, String>) -> IO(Outcome):
  match known:
    case Some{item}:
      do IO<Outcome>:
        return Done{item}
    case None{}:
      do IO<Outcome>:
        result : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query(
          "select n.nspname, t.typname, t.typtype, t.typelem, " ++
          "coalesce(e.typarray=t.oid and e.typdelim=',', false) " ++
          "from pg_catalog.pg_type t join pg_catalog.pg_namespace n on n.oid=t.typnamespace " ++
          "left join pg_catalog.pg_type e on e.oid=t.typelem where t.oid=" ++ U32.show(oid))
        loaded(result, oid, id)

def qualified(+schema: String, name: String) -> String:
  Text.choose(String, String.eq(schema, "pg_catalog"), "", identifier(schema) ++ "." ++ identifier(name))

@unsafe
def loaded(result: Result<&1, &1, U32 & String, Pg.Rows>, oid: U32, id: Maybe<&2, String>) -> IO(Outcome):
  match result:
    case Fail{failure}:
      do IO<Outcome>:
        return Fail{failure}
    case Done{(Some{schema} <> Some{name} <> Some{kind} <> Some{element} <> Some{is_array} <> Nil{}) <> Nil{}}:
      catalog_type(is_array, kind, schema, name, element, oid, id)
    case _:
      do IO<Outcome>:
        return missing(oid)

def nested(parsed: Result<&2, &2, String, U32>, id: Maybe<&2, String>, sql_type: String) -> IO(Outcome):
  match parsed:
    case Done{oid}:
      do IO<Outcome>:
        inner : Outcome <- codec(oid, id)
        return array(inner, sql_type)
    case Fail{message}:
      do IO<Outcome>:
        return Fail{(2, message)}

def enum_codec(id: Maybe<&2, String>, label: String, +sql_type: String) -> Codec:
  match id:
    case Some{SCon{'.',+name}}:
      Codec{"Gen." ++ name, "Gen.db_cell_" ++ name ++ "(CELL)", "#sGen.encode_" ++ name, sql_type, None{}}
    case _: enumeration(label, sql_type)

def catalog_type(is_array: String, kind: String, +schema: String, +name: String, element: String,
                 oid: U32, id: Maybe<&2, String>) -> IO(Outcome):
  match is_array kind:
    case "t" _: nested(Url.parse_u32(element), id, qualified(schema, name))
    case _ "e":
      do IO<Outcome>:
        return Done{enum_codec(id, schema ++ "." ++ name, qualified(schema, name))}
    case _ _:
      do IO<Outcome>:
        return missing(oid)

def key_result(result: Result<&1, &1, U32 & String, Pg.Rows>) -> Result<&1, &1, U32 & String, Maybe<&2, String>>:
  match result:
    case Fail{failure}: Fail{failure}
    case Done{(Some{"public"} <> Some{table} <> Nil{}) <> Nil{}}: Done{Some{table}}
    case Done{(Some{schema} <> Some{table} <> Nil{}) <> Nil{}}: Done{Some{schema ++ "." ++ table}}
    case Done{_}: Done{None{}}

def with_key(result: Result<&1, &1, U32 & String, Maybe<&2, String>>, oid: U32) -> IO(Outcome):
  match result:
    case Fail{failure}:
      do IO<Outcome>:
        return Fail{failure}
    case Done{id}: codec(oid, id)

def resolve_id(+oid: U32, +table: U32, +column: U32, lookup: Bool) -> IO(Outcome):
  match lookup:
    case False{}: codec(oid, None{})
    case True{}:
      do IO<Outcome>:
        found : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query(
          "select distinct n.nspname, t.relname from pg_catalog.pg_constraint c " ++
          "join pg_catalog.pg_class t on t.oid=case when c.contype='f' then c.confrelid else c.conrelid end " ++
          "join pg_catalog.pg_namespace n on n.oid=t.relnamespace " ++
          "where c.conrelid=" ++ U32.show(table) ++ " and c.conkey=array[" ++ U32.show(column) ++ "::smallint] " ++
          "and c.contype in ('p', 'f') and c.convalidated")
        with_key(key_result(found), oid)

def column(+oid: U32, +table: U32, +number: U32) -> IO(Outcome):
  resolve_id(oid, table, number, U32.is_eq(oid, 2950) && U32.is_gt(table, 0) &&
    U32.is_gt(number, 0) && U32.is_lt(number, 2147483648))

def linked(value: Json.Json, prefix: String, oid: U32, table: U32, number: U32) -> IO(Outcome):
  match value:
    case Json.Str{SCon{'@',name}}:
      do IO<Outcome>:
        raw : Outcome <- codec(oid,None{})
        return native(prefix,name,raw)
    case Json.Str{name}: do IO<Outcome>: return Done{shared(prefix,name,oid)}
    case _: column(oid,table,number)

def bound(bindings: Json.Json, prefix: String, +oid: U32, +table: U32, +number: U32) -> IO(Outcome):
  linked(Doc.get(bindings,U32.show(table) ++ "." ++ U32.show(number)),prefix,oid,table,number)
