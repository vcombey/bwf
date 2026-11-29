import Base
import ../../libs/json/Json.bend as Json
import ../Tooling/Syntax.bend as Lex

def Fields() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

def enqueue(items: List<&2, Json.Json>, pending: List<&2, Json.Json>) -> List<&2, Json.Json>:
  List.append(&2, Json.Json, items, pending)

@unsafe
def unique(nodes: List<&2, Json.Json>) -> Bool:
  match nodes:
    case Nil{}: True{}
    case Json.Obj{fields} <> rest: object(fields, [], rest)
    case Json.Arr{items} <> rest: unique(enqueue(items, rest))
    case _ <> rest: unique(rest)

def object(fields: Fields, +keys: List<&2, String>, +pending: List<&2, Json.Json>) -> Bool:
  match fields:
    case Nil{}: unique(pending)
    case (+name, value) <> tail:
      Lex.select(Bool, List.contains(~String, ~String.eq, keys, name), _ => False{},
        _ => object(tail, name <> keys, value <> pending))

def checked(result: Result<&2, &2, String, Json.Json>) -> Result<&2, &2, String, Json.Json>:
  match result:
    case Fail{error}: Fail{error}
    case Done{+value}:
      Lex.select(Result<&2, &2, String, Json.Json>, unique([value]), _ => Done{value},
        _ => Fail{"Duplicate OpenAPI JSON key"})

def parse(source: String) -> Result<&2, &2, String, Json.Json>:
  checked(Json.parse(source))
