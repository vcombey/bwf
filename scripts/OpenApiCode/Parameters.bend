import Base
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Parameter is Data:
  Parameter{label: String, field: String, kind: String, encode: String, decode: String, required: Bool, repeated: Bool, blank_is_absent: Bool}

def value_type(+kind: String, repeated: Bool) -> String:
  Text.choose(String, repeated, "Url.Values<" ++ kind ++ ">", kind)

def type_for(+kind: String, required: Bool, repeated: Bool) -> String:
  +value = value_type(kind, repeated)
  Text.choose(String, required, value, "Maybe<&2, " ++ value ++ ">")

def variable(index: U32) -> String:
  "a" ++ U32.show(index)

def labels(values: List<&2, Parameter>) -> List<&2, String>:
  match values:
    case Nil{}: []
    case Parameter{name, _, _, _, _, _, _, _} <> rest: String.quote(name) <> labels(rest)

def arguments(count: Nat, +index: U32) -> List<&2, String>:
  match count:
    case 0n: []
    case 1n+rest: variable(index) <> arguments(rest, U32.add(index, 1))

def declaration(parameters: List<&2, Parameter>, +index: U32) -> List<&2, String>:
  match parameters:
    case Nil{}: []
    case Parameter{_, _, kind, _, _, required, repeat, _} <> rest:
      (variable(index) ++ ": " ++ type_for(kind, required, repeat)) <> declaration(rest, U32.add(index, 1))

def fields(parameters: List<&2, Parameter>) -> List<&2, String>:
  match parameters:
    case Nil{}: []
    case Parameter{_, member, kind, _, _, required, repeat, _} <> rest:
      (member ++ ": " ++ type_for(kind, required, repeat)) <> fields(rest)

def all(input: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Parameter>>:
  match input:
    case Nil{}: Done{[]}
    case Json.Arr{Json.Str{label} <> Json.Str{field} <> Json.Str{kind} <> Json.Str{encoder} <> Json.Str{decoder} <>
         Json.Boolean{required} <> Json.Boolean{repeated} <> Json.Boolean{blank_is_absent} <> Nil{}} <> rest:
      do Result<&2, &2, String, List<&2, Parameter>>:
        tail : List<&2, Parameter> <- all(rest)
        return Parameter{label, field, kind, encoder, decoder, required, repeated, blank_is_absent} <> tail
    case _: Fail{"Invalid OpenAPI parameter descriptor"}
