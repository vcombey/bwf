import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def Value() -> Type:
  Result<&2, &2, String, Json.Json>

def Fields() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

def key(raw: Json.Json, line: String) -> Result<&2, &2, String, String>:
  match raw:
    case Json.Str{s}: Done{s}
    case Json.Number{n}: Done{n}
    case Json.Null{}: Done{"null"}
    case Json.Boolean{True{}}: Done{"true"}
    case Json.Boolean{False{}}: Done{"false"}
    case _: Fail{"Invalid YAML mapping key at line " ++ line}

@unsafe
def fields(pairs: List<&2, Json.Json>, +line: String, +seen: List<&2, String>) -> Result<&2, &2, String, Fields>:
  match pairs:
    case Nil{}: Done{[]}
    case Json.Arr{raw <> item <> Nil{}} <> rest:
      do Result<&2, &2, String, Fields>:
        +name : String <- key(raw, line)
        _ : Unit <- Lex.select(Result<&2, &2, String, Unit>, List.contains(~String, ~String.eq, seen, name),
          _ => Fail{"Duplicate YAML key at line " ++ line}, _ => Done{Unit{}})
        v : Json.Json <- document(item)
        tail : Fields <- fields(rest, line, name <> seen)
        return (name, v) <> tail
    case _: Fail{"Invalid YAML mapping at line " ++ line}

@unsafe
def values(items: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Json.Json>>:
  match items:
    case Nil{}: Done{[]}
    case x <> rest:
      do Result<&2, &2, String, List<&2, Json.Json>>:
        item : Json.Json <- document(x)
        tail : List<&2, Json.Json> <- values(rest)
        return item <> tail

def pair(item: Json.Json, line: String) -> Value:
  match item:
    case Json.Obj{(name, v) <> Nil{}}: Done{Json.Arr{[Json.Str{name}, v]}}
    case _: Fail{"Expected a single YAML pair at line " ++ line}

def entries(items: List<&2, Json.Json>, +line: String) -> Result<&2, &2, String, List<&2, Json.Json>>:
  match items:
    case Nil{}: Done{[]}
    case head <> rest:
      do Result<&2, &2, String, List<&2, Json.Json>>:
        value : Json.Json <- pair(head, line)
        tail : List<&2, Json.Json> <- entries(rest, line)
        return value <> tail

def container(tag: String, items: List<&2, Json.Json>, line: String) -> Value:
  match tag:
    case "map":
      do Result<&2, &2, String, Json.Json>:
        xs : Fields <- fields(items, line, [])
        return Json.Obj{xs}
    case "pairs":
      do Result<&2, &2, String, Json.Json>:
        xs : List<&2, Json.Json> <- values(items)
        pairs : List<&2, Json.Json> <- entries(xs, line)
        return Json.Arr{pairs}
    case _: Fail{"YAML " ++ tag ++ " cannot be represented in an OpenAPI JSON document"}

def document(raw: Json.Json) -> Value:
  match raw:
    case Json.Obj{(tag, Json.Arr{Json.Number{line} <> Json.Arr{items} <> Nil{}}) <> Nil{}}: container(tag, items, line)
    case Json.Obj{(tag, _) <> _}: Fail{"YAML " ++ tag ++ " cannot be represented in an OpenAPI JSON document"}
    case Json.Arr{items}:
      do Result<&2, &2, String, Json.Json>:
        xs : List<&2, Json.Json> <- values(items)
        return Json.Arr{xs}
    case _: Done{raw}
