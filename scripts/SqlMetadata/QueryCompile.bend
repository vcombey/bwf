import Base
import ../Tooling/Document.bend as Doc
import ../../libs/json/Json.bend as Json
import ./Postgres.bend as Pg
import ./Codecs.bend as Codecs
import ./Decode.bend as Decode
import ./Encode.bend as Encode
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def ResultOf(-A: Type) -> Type:
  Result<&1, &1, U32 & String, A>

def proceed(-A: Type, -B: Type, result: ResultOf(A), next: A -> IO(ResultOf(B))) -> IO(ResultOf(B)):
  match result:
    case Fail{failure}:
      do IO<ResultOf(B)>:
        return Fail{failure}
    case Done{value}: next(value)

def pg_oids_equal(left: List<&2, U32>, right: List<&2, U32>) -> Bool:
  match left right:
    case Nil{} Nil{}: True{}
    case old <> former new <> current: U32.is_eq(old, new) && pg_oids_equal(former, current)
    case _ _: False{}

def projection_equal(left: List<&2, Pg.Column>, right: List<&2, Pg.Column>) -> Bool:
  match left right:
    case Nil{} Nil{}: True{}
    case Pg.Column{+label, oid, table, num} <> former Pg.Column{expected, typ, relation, index} <> current:
      (String.eq(label, "?column?") || String.eq(label, expected)) && U32.is_eq(oid, typ) &&
        U32.is_eq(table, relation) && U32.is_eq(num, index) && projection_equal(former, current)
    case _ _: False{}

def compatible(before: Pg.Description, after: Pg.Description) -> Bool:
  (types, left) = before
  (expected, right) = after
  pg_oids_equal(types, expected) && projection_equal(left, right)

def column_oids(lines: List<&2, Pg.Column>) -> List<&2, U32>:
  match lines:
    case Nil{}: []
    case Pg.Column{_, oid, _, _} <> rest: oid <> column_oids(rest)

def validate_types(oids: List<&2, U32>) -> IO(ResultOf(Unit)):
  match oids:
    case Nil{}:
      do IO<ResultOf(Unit)>:
        return Done{Unit{}}
    case oid <> rest:
      do IO<ResultOf(Unit)>:
        codec : Codecs.Outcome <- Codecs.codec(oid, None{})
        proceed(Codecs.Codec, Unit, codec, _ => validate_types(rest))

def labels(columns: List<&2, Pg.Column>) -> List<&2, String>:
  match columns:
    case Nil{}: []
    case Pg.Column{label, _, _, _} <> rest: label <> labels(rest)

def included(name: String, values: List<&2, String>) -> Bool:
  List.contains(~String, ~String.eq, values, name)

def duplicates(names: List<&2, String>, +seen: List<&2, String>) -> List<&2, String>:
  match names:
    case Nil{}: []
    case +name <> +rest:
      Lex.select(List<&2, String>, included(name, seen), _ => duplicates(rest, seen),
        _ =>
          +tail = duplicates(rest, name <> seen)
          Text.choose(List<&2, String>, included(name, rest), name <> tail, tail))

def missing(left: List<&2, String>, +right: List<&2, String>) -> List<&2, String>:
  match left:
    case Nil{}: []
    case +name <> rest:
      +tail = missing(rest, right)
      Text.choose(List<&2, String>, included(name, right), tail, name <> tail)

def difference(label: String, values: List<&2, String>) -> List<&2, String>:
  match values:
    case Nil{}: []
    case _: [label ++ String.join(values, ", ")]

def position(+name: String, values: List<&2, String>, +start: U32) -> U32:
  match values:
    case Nil{}: start
    case key <> rest:
      Lex.select(U32, String.eq(name, key), _ => start, _ => position(name, rest, U32.add(start, 1)))

def positions(fields: List<&2, String>, +values: List<&2, String>) -> List<&2, U32>:
  match fields:
    case Nil{}: []
    case field <> rest: position(field, values, 0) <> positions(rest, values)

type Record is Data:
  Record{name: String, fields: List<&2, String>, conversions: List<&2, Text.Field>}

def order_differences(differences: List<&2, String>, record: String, fields: List<&2, String>,
                      available: List<&2, String>) -> ResultOf(Maybe<&2, List<&2, U32>>):
  match differences:
    case Nil{}: Done{Some{positions(fields, available)}}
    case _: Fail{(2, "SQL record " ++ record ++ " does not match the SQL projection (" ++ String.join(differences, "; ") ++ ")")}

def match_order(already: List<&2, String>, +name: String, +fields: List<&2, String>,
                +available: List<&2, String>) -> ResultOf(Maybe<&2, List<&2, U32>>):
  match already:
    case Nil{}:
      order_differences(List.append(&2, String, difference("missing columns: ", missing(fields, available)),
        difference("unexpected columns: ", missing(available, fields))), name, fields, available)
    case _:
      Fail{(2, "SQL record " ++ name ++ " has duplicate result labels: " ++ String.join(already, ", ") ++ ". Use SQL aliases.")}

def order_labels(+name: String, fields: List<&2, String>, +available: List<&2, String>) -> ResultOf(Maybe<&2, List<&2, U32>>):
  match available:
    case Nil{}: Fail{(2, "SQL record " ++ name ++ " requires a statement that returns columns")}
    case _: match_order(duplicates(available, []), name, fields, available)

def order(record: Maybe<&2, Record>, columns: List<&2, Pg.Column>) -> ResultOf(Maybe<&2, List<&2, U32>>):
  match record:
    case None{}: Done{None{}}
    case Some{Record{name, fields, _}}: order_labels(name, fields, labels(columns))

def conversions(record: Maybe<&2, Record>) -> List<&2, Text.Field>:
  match record:
    case Some{Record{_, _, fields}}: fields
    case None{}: []

# Lower maps this diagnostic back to the original interpolation.
def maybe_assignment() -> String:
  "Maybe parameter $"

type Hint is Data:
  Hint{array: Bool, nullable: Bool, nullable_items: Bool, nominal: Bool, u32: Bool, member: String}

def array_flags(hints: List<&2, Hint>) -> List<&2, Bool>:
  match hints:
    case Nil{}: []
    case Hint{array, _, _, _, _, _} <> rest: array <> array_flags(rest)

def nonspace(content: List<&2, String>) -> List<&2, String>:
  match content:
    case Nil{}: []
    case +head <> rest:
      +tail = nonspace(rest)
      Text.choose(List<&2, String>, String.is_empty(String.trim(head)), tail, head <> tail)

def constraint_mode(+mode: String) -> Bool:
  String.eq(mode, "deferred") || String.eq(mode, "immediate")

def constraint_endings(tokens: List<&2, String>) -> Bool:
  match tokens:
    case mode <> Nil{}: constraint_mode(String.to_lower(mode))
    case mode <> ";" <> Nil{}: constraint_mode(String.to_lower(mode))
    case _: False{}

def constraints(tokens: List<&2, String>) -> Bool:
  match tokens:
    case keyword <> object <> selector <> rest:
      String.eq(String.to_lower(keyword), "set") && String.eq(String.to_lower(object), "constraints") &&
        String.eq(String.to_lower(selector), "all") && constraint_endings(rest)
    case _: False{}

def prepend(-A: Data, value: A, tail: ResultOf(List<&2, A>)) -> ResultOf(List<&2, A>):
  match tail:
    case Done{rest}: Done{value <> rest}
    case Fail{failure}: Fail{failure}

def element(oid: U32) -> String:
  match oid:
    case 1000: "16"
    case 1005: "21"
    case 1007: "23"
    case 1009: "25"
    case 1014: "1042"
    case 1015: "1043"
    case 1016: "20"
    case 2951: "2950"
    case _: U32.show(oid)

def target(oid: U32, found: Maybe<&2,String>, nominal: Bool, +member: String, shared: Json.Json) -> Maybe<&2,String>:
  match found:
    case Some{SCon{'.',+name}}:
      +parent = Doc.text(Doc.get(Doc.get(shared,"variants"),member))
      Some{"." ++ Text.choose(String,String.eq(parent,name),member,name)}
    case None{}:
      +source = Doc.text(Doc.get(Doc.get(shared,"types"),member))
      Text.choose(Maybe<&2,String>,String.eq(element(oid),source),Some{"." ++ member},None{})
    case _: Text.choose(Maybe<&2,String>,nominal,found,None{})

def input_codec(oid: U32, found: Maybe<&2,String>, selected: Maybe<&2,String>) -> IO(Codecs.Outcome):
  match found:
    case Some{"!conflict"}:
      do IO<Codecs.Outcome>:
        return Fail{(2,"The same SQL parameter is used for incompatible column types")}
    case _: Codecs.codec(oid,selected)

def inputs(oids: List<&2, U32>, hints: List<&2, Hint>, +index: U32, +keys: List<&2, Text.Field>, +variants: Json.Json)
           -> IO(ResultOf(List<&2, Encode.Parameter>)):
  match oids hints:
    case +oid <> rest Hint{_, outer, inner, nominal, u32, member} <> following:
      +found = Text.lookup(keys,U32.show(index))
      +selected = target(oid,found,nominal,member,variants)
      do IO<ResultOf(List<&2, Encode.Parameter>)>:
        codec : Codecs.Outcome <- input_codec(oid,found,selected)
        proceed(Codecs.Codec, List<&2, Encode.Parameter>, codec, item =>
          do IO<ResultOf(List<&2, Encode.Parameter>)>:
            tail : ResultOf(List<&2, Encode.Parameter>) <- inputs(rest, following, U32.add(index, 1), keys,variants)
            # Only bigint (OID 20) can represent every U32 among PostgreSQL integers.
            return prepend(Encode.Parameter, Encode.Parameter{U32.show(oid), item, outer, inner, u32 && U32.is_eq(oid, 20) && Bool.not(Maybe.is_some(&2,String,selected))}, tail))
    case _ _:
      do IO<ResultOf(List<&2, Encode.Parameter>)>:
        return Done{[]}

def integer_column(+label: String, oid: String, nullable: Bool, +kind: String) -> ResultOf(Decode.Column):
  Text.choose(ResultOf(Decode.Column), String.eq(kind, "Sql.Integer") && Bool.not(nullable),
    Done{Decode.Column{label, oid, Codecs.scalar("String", "text_cell", ""), False{}, False{}}},
    Fail{(2, "SQL field " ++ label ++ " requires a non-null PostgreSQL integer for the OpenAPI type")})

def output(mode: Maybe<&2, String>, +label: String, oid: String, +codec: Codecs.Codec, nullable: Bool) -> ResultOf(Decode.Column):
  match mode:
    case Some{"text"}:
      Codecs.Codec{kind, _, _, _, _} = codec
      Text.choose(ResultOf(Decode.Column),String.eq(kind,"String") && Bool.not(nullable),
        Done{Decode.Column{label,oid,codec,False{},False{}}},
        Fail{(2,"SQL field " ++ label ++ " requires non-null text for the OpenAPI type")})
    case Some{"integer"}:
      Codecs.Codec{kind, _, _, _, _} = codec
      integer_column(label, oid, nullable, kind)
    case Some{"array"}: Done{Decode.Column{label, oid, codec, nullable, True{}}}
    case _: Done{Decode.Column{label, oid, codec, nullable, False{}}}

def outputs(columns: List<&2, Pg.Column>, facts: List<&2, Bool>, +adapters: List<&2, Text.Field>, +bindings: Json.Json) -> IO(ResultOf(List<&2, Decode.Column>)):
  match columns facts:
    case Pg.Column{+label, +oid, relation, index} <> rest optional <> following:
      do IO<ResultOf(List<&2, Decode.Column>)>:
        codec : Codecs.Outcome <- Codecs.bound(bindings, "Gen.", oid, relation, index)
        proceed(Codecs.Codec, List<&2, Decode.Column>, codec, item =>
          proceed(Decode.Column, List<&2, Decode.Column>, output(Text.lookup(adapters, label), label, U32.show(oid), item, optional), column =>
            do IO<ResultOf(List<&2, Decode.Column>)>:
              tail : ResultOf(List<&2, Decode.Column>) <- outputs(rest, following, adapters,bindings)
              return prepend(Decode.Column, column, tail)))
    case _ _:
      do IO<ResultOf(List<&2, Decode.Column>)>:
        return Done{[]}
