import Base
import ./JsonCode.bend as C
import ./Routes.bend as Routes
import ./Schema.bend as Schema
import ../Tooling/Document.bend as Doc
import ../Tooling/Names.bend as Names
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Field is Data:
  Field{wire: String, label: String, variable: String, required: Bool, codec: C.Codec}

def fields(rows: List<&2, Json.Json>, +index: U32) -> List<&2, Field>:
  match rows:
    case Json.Arr{Json.Str{+key} <> Json.Boolean{required} <> child <> Nil{}} <> tail:
      Field{Json.quote(key), Names.identifier(key), "v" ++ U32.show(index), required, C.codec(child)} <> fields(tail, U32.add(index, 1))
    case _: []

def declared(f: Field) -> String:
  Field{_, label, _, required, C.Codec{+kind, _, _}} = f
  label ++ ": " ++ Text.choose(String, required, kind, "Maybe<&2, " ++ kind ++ ">")

def binding(f: Field) -> String:
  Field{_, _, variable, _, _} = f
  variable

def key(f: Field) -> String:
  Field{wire, _, _, _, _} = f
  wire

def member_pairs(xs: List<&2, Field>) -> List<&2, String>:
  match xs:
    case Field{wire, _, variable, True{}, C.Codec{_, writer, _}} <> tail:
      ("(" ++ wire ++ ", (" ++ writer ++ ")(" ++ variable ++ "))") <> member_pairs(tail)
    case _ <> tail: member_pairs(tail)
    case Nil{}: []

def append_pairs(pairs: String, extra: String) -> String:
  "List.append(&2, Sigma<&2, &2, String, _ => Json.Json>, " ++ pairs ++ ", " ++ extra ++ ")"

def optional_pairs(xs: List<&2, Field>, pairs: String) -> String:
  match xs:
    case Field{wire, _, variable, False{}, C.Codec{kind, writer, _}} <> tail:
      optional_pairs(tail, append_pairs(pairs, "Contract.optional_field(~" ++ kind ++ ", ~(" ++ writer ++ "), " ++ wire ++ ", " ++ variable ++ ")"))
    case _ <> tail: optional_pairs(tail, pairs)
    case Nil{}: pairs

def read_field(f: Field) -> String:
  Field{+wire, _, variable, +required, C.Codec{+kind, _, +read}} = f
  +field = "Json.field(obj, " ++ wire ++ ")"
  "    " ++ variable ++ Text.choose(String, required,
    " : " ++ kind ++ " <- Contract.required_json(~" ++ kind ++ ", ~" ++ read ++ ", " ++ wire ++ ", " ++ field ++ ")",
    " : Maybe<&2, " ++ kind ++ "> <- Contract.optional_json(~" ++ kind ++ ", ~" ++ read ++ ", " ++ field ++ ")") ++ "\n"

type Extras is Data:
  Extras{defs: List<&2, Json.Json>, field: List<&2, String>, variable: List<&2, String>, pairs: String, read: String}

def typed_extras(child: C.Codec, name: String, label: String, +variable: String, +keys: String, pairs: String) -> Extras:
  C.Codec{+kind, writer, read} = child
  +extra = name ++ "Extras"
  +rows = C.pairs(kind)
  proof = Schema.refinement(extra, rows, "rows", "Contract.fresh_keys(~" ++ kind ++ ", rows, [" ++ keys ++ "])", "Duplicate or declared key in " ++ extra, "rows")
  code = proof ++ "\n\ndef pairs_" ++ extra ++ "(v: " ++ extra ++ ") -> " ++ C.pairs("Json.Json") ++ ":\n  " ++ extra ++ "{rows, _} = v\n  Contract.map_pairs(~" ++ kind ++ ", ~(" ++ writer ++ "), rows)"
  get = "    extra_rows : " ++ rows ++ " <- Contract.read_extras(~" ++ kind ++ ", ~" ++ read ++ ", obj, [" ++ keys ++ "])\n    " ++ variable ++ " : " ++ extra ++ " <- make_" ++ extra ++ "(extra_rows)\n"
  Extras{[C.entry(extra, code)], [label ++ ": " ++ extra], [variable], append_pairs(pairs, "pairs_" ++ extra ++ "(" ++ variable ++ ")"), get}

def extras(child: Json.Json, name: String, label: String, variable: String, keys: String, pairs: String) -> Extras:
  match child:
    case Json.Null{}: Extras{[], [], [], pairs, ""}
    case _: typed_extras(C.codec(child), name, label, variable, keys, pairs)

def record(+name: String, +members: List<&2, Field>, +keys: String, more: Extras, closed: Bool) -> C.Code:
  Extras{defs, labels, variables, pairs, extra_read} = more
  +binds = String.join(List.append(&2, String, Doc.map2(~Field, ~String, ~binding, members), variables), ", ")
  labels = List.append(&2, String, Doc.map2(~Field, ~String, ~declared, members), labels)
  +write = "json_" ++ name
  +read = "read_json_" ++ name
  body = "type " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ String.join(labels, ", ") ++ "}\n\ndef " ++ write ++ "(row: " ++ name ++ ") -> Json.Json:\n  " ++ name ++ "{" ++ binds ++ "} = row\n  Json.Obj{" ++ pairs ++ "}"
  check = "  +obj = value\n  do " ++ Routes.result(name) ++ ":\n    checked : Unit <- Contract.check_object(obj, [" ++ keys ++ "], " ++ Text.choose(String, closed, "True{}", "False{}") ++ ")\n"
  decoder = check ++ String.join(Doc.map2(~Field, ~String, ~read_field, members), "") ++ extra_read ++ "    return " ++ name ++ "{" ++ binds ++ "}"
  C.Code{C.Codec{name, write, read}, List.append(&2, Json.Json, defs, [C.entry(write, body)]), [C.reader(read, name, decoder)]}

def build(+name: String, +data: Json.Json) -> C.Code:
  +members = fields(Doc.items(Doc.get(data, "fields")), 0)
  +keys = String.join(Doc.map2(~Field, ~String, ~key, members), ", ")
  pairs = optional_pairs(members, "[" ++ String.join(member_pairs(members), ", ") ++ "]")
  more = extras(Doc.get(data, "extra"), name, Doc.text(Doc.get(data, "label")), "v" ++ Nat.show(List.length(&2, Field, members)), keys, pairs)
  record(name, members, keys, more, Doc.truth(Doc.get(data, "closed")))
