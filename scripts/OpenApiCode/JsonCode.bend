import Base
import ./Routes.bend as Routes
import ./Schema.bend as Schema
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Codec is Data:
  Codec{kind: String, writer: String, reader: String}

type Code is Data:
  Code{codec: Codec, writers: List<&2, Json.Json>, readers: List<&2, Json.Json>}

def description(output: Code) -> Json.Json:
  Code{Codec{kind, writer, reader}, writers, readers} = output
  Json.Arr{[Json.Arr{[Json.Str{kind}, Json.Str{writer}, Json.Str{reader}]}, Json.Arr{writers}, Json.Arr{readers}]}

def codec(input: Json.Json) -> Codec:
  match input:
    case Json.Arr{Json.Str{kind} <> Json.Str{writer} <> Json.Str{reader} <> Nil{}}: Codec{kind, writer, reader}
    case _: Codec{"", "", ""}

def entry(key: String, source: String) -> Json.Json:
  Json.Arr{[Json.Str{key}, Json.Str{source}]}

def rows(item: String) -> String:
  "List<&2, " ++ item ++ ">"

def pairs(item: String) -> String:
  rows("Sigma<&2, &2, String, _ => " ++ item ++ ">")

def reader(+fn: String, kind: String, body: String) -> Json.Json:
  entry(fn, "def " ++ fn ++ "(value: Json.Json) -> " ++ Routes.result(kind) ++ ":\n" ++ body)

def make(+name: String, +typ: String, declare: String, variable: String, body: String, read: String) -> Code:
  +write = "json_" ++ name
  +decode = "read_json_" ++ name
  Code{Codec{typ, write, decode},
    [entry(write, declare ++ "def " ++ write ++ "(" ++ variable ++ ": " ++ typ ++ ") -> Json.Json:\n  " ++ body)],
    [reader(decode, typ, read)]}

def collection(tag: String, +name: String, child: Codec) -> Code:
  match tag:
    case "map":
      Codec{+item, writer, read} = child
      +list = pairs(item)
      proof = Schema.refinement(name, list, "rows", "Contract.fresh_keys(~" ++ item ++ ", rows, [])",
        "Duplicate key in " ++ name, "rows")
      make(name, name, proof ++ "\n\n", "v",
        name ++ "{rows, _} = v\n  Json.Obj{Contract.map_pairs(~" ++ item ++ ", ~(" ++ writer ++ "), rows)}",
        "  do " ++ Routes.result(name) ++ ":\n    rows : " ++ list ++ " <- Contract.read_map(~" ++ item ++
        ", ~" ++ read ++ ", value)\n    make_" ++ name ++ "(rows)")
    case _:
      Codec{+item, writer, read} = child
      make(name, "Maybe<&2, " ++ item ++ ">", "", "v", "Contract.json_nullable(~" ++ item ++ ", ~(" ++ writer ++ "), v)",
        "  Contract.read_nullable(~" ++ item ++ ", ~" ++ read ++ ", value)")

def scalar_functions(tag: String) -> String & String:
  match tag:
    case "string": ("Str", "Json.string")
    case "integer": ("Number", "Contract.json_integer")
    case "number": ("Number", "Contract.json_number")
    case _: ("Boolean", "Contract.json_boolean")

def scalar_parts(functions: String & String, name: String, +tag: String, child: Codec) -> Code:
  (ctor, extract) = functions
  Codec{+kind, show, parse} = child
  +wrapped = show ++ "(v)"
  +bool = String.eq(tag, "boolean")
  payload = Text.choose(String, bool, Text.choose(String, String.eq(kind, "Bool"), "v", "String.eq(" ++ wrapped ++ ", \"true\")"), wrapped)
  make(name, kind, "", "v", "Json." ++ ctor ++ "{" ++ payload ++ "}",
    "  do " ++ Routes.result(kind) ++ ":\n    text : String <- " ++ extract ++ "(value)\n    " ++ parse ++ "(text)")

def bounded(name: String, +bound: Maybe<&2, Json.Json>, +low: Bool, +item: String) -> Result<&2, &2, String, String>:
  match bound:
    case None{}: Done{""}
    case Some{Json.Number{+n}}:
      Lex.select(Result<&2, &2, String, String>, Json.number_valid(n, 0) && Bool.not(String.starts_with(n, "-") ||
        String.contains(n, ".") || String.contains(String.to_lower(n), "e")),
        _ => Done{Text.choose(String, low && String.eq(n, "0"), "", "Nat." ++ Text.choose(String, low, "is_ge", "is_le") ++
          "(List.length(&2, " ++ item ++ ", rows), " ++ n ++ "n)")},
        _ => Fail{name ++ ": invalid " ++ Text.choose(String, low, "minItems", "maxItems")})
    case _: Fail{name ++ ": invalid " ++ Text.choose(String, low, "minItems", "maxItems")}

def distinct(flag: Maybe<&2, Json.Json>, item: String, key: String, name: String) -> Result<&2, &2, String, String>:
  match flag:
    case Some{Json.Boolean{True{}}}: Done{"Contract.distinct_keys(~" ++ item ++ ", ~(" ++ key ++ "), rows, [])"}
    case Some{Json.Boolean{False{}}}: Done{""}
    case None{}: Done{""}
    case _: Fail{name ++ ": expected boolean uniqueItems"}

def array_shape(conditions: List<&2, String>, +name: String, +list: String, elements: String, +call: String) -> Code:
  match conditions:
    case Nil{}: make(name, list, "", "rows", elements, "  " ++ call)
    case _:
      proof = Schema.refinement(name, list, "rows", String.join(conditions, " && "), "Invalid " ++ name ++ " array", "rows")
      make(name, name, proof ++ "\n\n", "value", name ++ "{rows, _} = value\n  " ++ elements,
        "  do " ++ Routes.result(name) ++ ":\n    rows : " ++ list ++ " <- " ++ call ++ "\n    make_" ++ name ++ "(rows)")

def array_code(conditions: List<&2, String>, +name: String, +item: String, writer: String, read: String) -> Code:
  +list = rows(item)
  +elements = "Json.Arr{Contract.json_items(~" ++ item ++ ", ~(" ++ writer ++ "), rows)}"
  +call = "Contract.read_array(~" ++ item ++ ", ~" ++ read ++ ", value)"
  array_shape(conditions, name, list, elements, call)

def array(+name: String, child: Codec, +schema: Json.Json, key: String) -> Result<&2, &2, String, Code>:
  Codec{+item, writer, read} = child
  do Result<&2, &2, String, Code>:
    low : String <- bounded(name, Json.field(schema, "minItems"), True{}, item)
    hi : String <- bounded(name, Json.field(schema, "maxItems"), False{}, item)
    unique : String <- distinct(Json.field(schema, "uniqueItems"), item, key, name)
    return array_code(List.filter(~String, ~(s => Bool.not(String.is_empty(s))), [low, hi, unique]), name, item, writer, read)

def code(tag: String, +name: String, +data: Json.Json) -> Result<&2, &2, String, Code>:
  match tag:
    case "scalar":
      +kind = Doc.text(Doc.get(data, "wire"))
      Done{scalar_parts(scalar_functions(kind), name, kind, codec(Doc.get(data, "child")))}
    case "array": array(name, codec(Doc.get(data, "child")), Doc.get(data, "schema"), Doc.text(Doc.get(data, "key")))
    case "maybe": Done{collection(tag, name, codec(Doc.get(data, "child")))}
    case "map": Done{collection(tag, name, codec(Doc.get(data, "child")))}
    case _: Fail{"Unsupported JSON codec descriptor"}

def build(args: List<&2, Json.Json>) -> Result<&2, &2, String, Json.Json>:
  match args:
    case Json.Str{tag} <> Json.Str{name} <> data <> Nil{}:
      do Result<&2, &2, String, Json.Json>:
        value : Code <- code(tag, name, data)
        return description(value)
    case _: Fail{"Invalid JSON codec descriptor"}
