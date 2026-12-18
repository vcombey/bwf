import Base
import ./Codecs.bend as Codecs
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Encoder is Data:
  Encoder{kind: String, call: String, source: String}

type Parameter is Data:
  Parameter{oid: String, codec: Codecs.Codec, nullable: Bool, nullable_items: Bool, u32: Bool}

def field(+kind: String, nullable: Bool) -> String:
  Text.choose(String, nullable, "Maybe<&2, " ++ kind ++ ">", kind)

def unwrap(+kind: String, +ctor: String) -> String:
  match ctor:
    case "Uuid": "  Sql.Uuid{value, _} = parameter\n  value"
    case "Bytes": "  Sql.Bytes{value, _} = parameter\n  \"\\\\x\" ++ value"
    case "Id": "  Sql.Id{value, _} = parameter\n  value"
    case SNil{}: Text.choose(String, String.eq(kind, "Bool"), "  Text.choose(String, parameter, \"t\", \"f\")", "  parameter")
    case _:
      Lex.select(String, String.starts_with(ctor, "#"), _ =>
        "  " ++ String.drop(ctor,2n) ++ "(parameter)", _ =>
        "  Sql." ++ ctor ++ "{value} = parameter\n  value")

def scalar_body(+kind: String, ctor: String) -> String & String:
  Text.choose(String & String, String.eq(kind, "Json.Json"),
    ("Sql.JsonText", "  Sql.JsonText{value, _} = parameter\n  value"), (kind, unwrap(kind, ctor)))

def scalar_signature(parts: String & String, +encoder: String) -> Encoder:
  (+kind, body) = parts
  Encoder{kind, encoder, "def " ++ encoder ++ "(parameter: " ++ kind ++ ") -> String:\n" ++ body ++ "\n\n"}

def scalar(codec: Codecs.Codec, encoder: String) -> Encoder:
  match codec:
    case Codecs.Codec{kind, _, ctor, _, _}: scalar_signature(scalar_body(kind, ctor), encoder)

def each_cell(nullable: Bool, +encoder: String, +cells: String) -> String:
  match nullable:
    case False{}: "    case value <> rest: Some{" ++ encoder ++ "(value)} <> " ++ cells ++ "(rest)"
    case True{}: "    case None{} <> rest: None{} <> " ++ cells ++ "(rest)\n" ++
      "    case Some{value} <> rest: Some{" ++ encoder ++ "(value)} <> " ++ cells ++ "(rest)"

def array_rows(+kind: String, +encoder: String, +cells: String, +array: String, nullable: Bool,
               source: String) -> Encoder:
  Encoder{kind, array, source ++
    "def " ++ cells ++ "(items: " ++ kind ++ ") -> List<&2, Maybe<&2, String>>:\n" ++
    "  match items:\n    case Nil{}: []\n" ++ each_cell(nullable, encoder, cells) ++ "\n\n" ++
    "def " ++ array ++ "(items: " ++ kind ++ ") -> String:\n" ++
    "  \"{\" ++ Sql.array_join(" ++ cells ++ "(items)) ++ \"}\"\n\n"}

def array(items: Encoder, +nullable: Bool) -> Encoder:
  match items:
    case Encoder{kind, +encoder, source}:
      array_rows("List<&2, " ++ field(kind, nullable) ++ ">", encoder,
        encoder ++ "_cells", encoder ++ "_array", nullable, source)

def optional_signature(+kind: String, +encoder: String, +name: String, source: String) -> Encoder:
  +optional = field(kind, True{})
  Encoder{optional, name, source ++
    "def type_" ++ encoder ++ "() -> Data:\n  " ++ kind ++ "\n\n" ++
    "def " ++ name ++ "(value: " ++ optional ++ ") -> Maybe<&2, String>:\n" ++
    "  match value:\n    case None{}: None{}\n" ++
    "    case Some{item}: Some{" ++ encoder ++ "(item)}\n\n"}

def optional_argument(optional: Encoder, name: String) -> Encoder:
  match optional:
    case Encoder{kind, encoder, source}: Encoder{kind, encoder ++ "(" ++ name ++ ")", source}

def argument(nullable: Bool, literal: Encoder, name: String) -> Encoder:
  match nullable literal:
    case False{} Encoder{kind, encoder, source}:
      Encoder{kind, "Some{" ++ encoder ++ "(" ++ name ++ ")}", source}
    case True{} Encoder{kind, +encoder, source}:
      optional_argument(optional_signature(kind, encoder, encoder ++ "_optional", source), name)

def encoder_for(+codec: Codecs.Codec, name: String, nullable_items: Bool, u32: Bool) -> Encoder:
  match codec u32:
    case _ True{}: scalar_signature(("U32", "  U32.show(parameter)"), name)
    case Codecs.Codec{_, _, _, _, Some{inner}} _: array(scalar(inner, name), nullable_items)
    case _ _: scalar(codec, name)

type Arguments is Data:
  Arguments{oids: List<&2, String>, kinds: List<&2, String>, values: List<&2, String>,
            required_types: List<&2, String>, has_named_type: Bool, source: String}

def pg_type(type_name: String) -> String:
  match type_name:
    case SNil{}: "None{}"
    case _: "Some{" ++ Codecs.literal(type_name) ++ "}"

def add(oid: String, +sql_type: String, encoded: Encoder, name: String, tail: Arguments) -> Arguments:
  match encoded tail:
    case Encoder{kind, value, implementation} Arguments{oids, kinds, values, types, named, source}:
      Arguments{oid <> oids, (name ++ ": " ++ kind) <> kinds, value <> values,
        pg_type(sql_type) <> types, named || Bool.not(String.is_empty(sql_type)), implementation ++ source}

def pg_name(codec: Codecs.Codec) -> String:
  match codec:
    case Codecs.Codec{_, _, _, sql_type, _}: sql_type

def encode(parameters: List<&2, Parameter>, +prefix: String, +index: U32) -> Arguments:
  match parameters:
    case Nil{}: Arguments{[], [], [], [], False{}, ""}
    case Parameter{oid, +codec, optional, optional_items, u32} <> tail:
      +name = "p" ++ U32.show(index)
      encoded = argument(optional, encoder_for(codec, "encode_" ++ prefix ++ "_" ++ U32.show(index), optional_items, u32), name)
      add(oid, pg_name(codec), encoded, name, encode(tail, prefix, U32.add(index, 1)))
