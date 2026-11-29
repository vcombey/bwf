import Base
import ./Codecs.bend as Codecs
import ./Encode.bend as Encode
import ../../libs/http/Text.bend as Text

type Column is Data:
  Column{label: String, oid: String, codec: Codecs.Codec, nullable: Bool, required_elements: Bool}

type Decoder is Data:
  Decoder{kind: String, call: String, source: String}

def outcome(kind: String) -> String:
  "Result<&2, &2, String, " ++ kind ++ ">"

def field_header(name: String, kind: String) -> String:
  "def " ++ name ++ "(cell: Maybe<&2, String>) -> " ++ outcome(kind) ++ ":\n"

def scalar_body(+template: String) -> String:
  String.take(template, Nat.sub(String.length(template), 5n)) ++ "cell)"

def null_element(required: Bool, +kind: String, scan: String) -> String:
  match required:
    case True{}: "    case Json.Null{} <> _: Fail{\"Unexpected SQL NULL array element\"}\n"
    case False{}: "    case Json.Null{} <> tail:\n      do " ++ outcome(kind) ++ ":\n" ++
      "        rest : " ++ kind ++ " <- " ++ scan ++ "(tail)\n        return None{} <> rest\n"

def array_body(item: Decoder, +name: String, +kind: String, +required: Bool) -> Decoder:
  Decoder{item_kind, item_call, implementation} = item
  +scan = name ++ "_array"
  +result = outcome(kind)
  Decoder{kind, name, implementation ++
    "def " ++ scan ++ "(items: List<&2, Json.Json>) -> " ++ result ++ ":\n" ++
    "  match items:\n    case Nil{}: Done{[]}\n" ++ null_element(required, kind, scan) ++
    "    case Json.Str{text} <> tail:\n      do " ++ result ++ ":\n" ++
    "        value : " ++ item_kind ++ " <- " ++ item_call ++ "(Some{text})\n" ++
    "        rest : " ++ kind ++ " <- " ++ scan ++ "(tail)\n        return " ++ Text.choose(String, required, "value", "Some{value}") ++ " <> rest\n" ++
    "    case _: Fail{\"Invalid PostgreSQL array element\"}\n\n" ++
    field_header(name, kind) ++ "  do " ++ result ++ ":\n" ++
    "    json : Json.Json <- Sql.json_cell(cell)\n    items : List<&2, Json.Json> <- Sql.array_items(json)\n" ++
    "    " ++ scan ++ "(items)\n\n"}

def field(codec: Codecs.Codec, +name: String, +required: Bool) -> Decoder:
  match codec:
    case Codecs.Codec{+kind, template, _, _, None{}}:
      Decoder{kind, name, field_header(name, kind) ++ "  " ++ scalar_body(template) ++ "\n\n"}
    case Codecs.Codec{kind, _, _, _, Some{+inner}}:
      Codecs.Codec{item, _, _, _, _} = inner
      array_body(field(inner, name ++ "_element", False{}), name, Text.choose(String, required, "List<&2, " ++ item ++ ">", kind), required)

def optional_kind(+kind: String, +wrapped: String, call: String, +name: String, implementation: String) -> Decoder:
  Decoder{wrapped, name, implementation ++
    field_header(name, wrapped) ++ "  match cell:\n    case None{}: Done{None{}}\n" ++
    "    case Some{x}:\n      do " ++ outcome(wrapped) ++ ":\n" ++
    "        value : " ++ kind ++ " <- " ++ call ++ "(Some{x})\n        return Some{value}\n\n"}

def optional(nullable: Bool, decoder: Decoder) -> Decoder:
  match nullable decoder:
    case False{} _: decoder
    case True{} Decoder{+kind, +call, source}:
      optional_kind(kind, Encode.field(kind, True{}), call, call ++ "_optional", source)

def column_kind(name: String, array: Maybe<&2, Codecs.Codec>) -> String:
  match name array:
    case SNil{} None{}: "Column"
    case SNil{} Some{_}: "ArrayColumn"
    case _ None{}: "NamedColumn"
    case _ Some{_}: "NamedArrayColumn"

def describe(+label: String, oid: String, nullable: Bool, codec: Codecs.Codec) -> String:
  Codecs.Codec{_, _, _, +sql_type, element} = codec
  "Pg." ++ column_kind(sql_type, element) ++ "{" ++ Codecs.literal(label) ++ ", " ++
  Text.choose(String, String.is_empty(sql_type), oid, Codecs.literal(sql_type)) ++ ", " ++
  Text.choose(String, nullable, "True{}", "False{}") ++ "}"

type Columns is Data:
  Columns{kinds: List<&2, String>, checks: List<&2, String>, values: List<&2, String>,
          cells: List<&2, String>, expected: List<&2, String>, source: String}

def add(decoder: Decoder, +index: String, +description: String, +describe_column: Bool, columns: Columns) -> Columns:
  match decoder columns:
    case Decoder{+kind, call, implementation} Columns{kinds, checks, values, cells, +expected, source}:
      Columns{kind <> kinds, ("        v" ++ index ++ " : " ++ kind ++ " <- " ++ call ++ "(c" ++ index ++ ")\n") <> checks,
        ("v" ++ index) <> values, ("c" ++ index) <> cells,
        Text.choose(List<&2, String>, describe_column, description <> expected, expected),
        implementation ++ source}

def columns(items: List<&2, Column>, +suffix: String, +index: U32, +include_contract: Bool) -> Columns:
  match items:
    case Nil{}: Columns{[], [], [], [], [], ""}
    case Column{label, oid, +codec, +nullable, required} <> rest:
      +position = U32.show(index)
      add(optional(nullable, field(codec, "cell_" ++ suffix ++ "_" ++ position, required)), position,
        describe(label, oid, nullable, codec), include_contract, columns(rest, suffix, U32.add(index, 1), include_contract))
