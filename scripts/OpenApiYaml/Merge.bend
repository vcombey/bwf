import Base
import ../../libs/json/Json.bend as Json
import ../Tooling/Syntax.bend as Lex

def Outcome() -> Type:
  Result<&2, &2, String, List<&2, Json.Json>>

def invalid(line: U32) -> Outcome:
  Fail{"Expected a YAML mapping in merge at line " ++ U32.show(line)}

def parts(items: List<&2, Json.Json>, line: U32) -> Outcome:
  match items:
    case Json.Number{_} <> Json.Arr{pairs} <> Nil{}: Done{pairs}
    case _: invalid(line)

def source(value: Json.Json, +line: U32) -> Outcome:
  match value:
    case Json.Obj{(key, Json.Arr{items}) <> Nil{}}:
      Lex.select(Outcome, String.eq(key, "map"), _ => parts(items, line), _ => invalid(line))
    case _: invalid(line)

def append(-A: Data, left: List<&2, A>, right: List<&2, A>) -> List<&2, A>:
  List.append(&2, A, left, right)

def from_sources(input: List<&2, Json.Json>, +line: U32) -> Outcome:
  match input:
    case Nil{}: Done{[]}
    case item <> rest:
      do Result<&2, &2, String, List<&2, Json.Json>>:
        current : List<&2, Json.Json> <- source(item, line)
        tail : List<&2, Json.Json> <- from_sources(rest, line)
        return append(Json.Json, current, tail)

def merge(value: Json.Json, line: U32) -> Outcome:
  match value:
    case Json.Arr{items}: from_sources(List.reverse(&2, Json.Json, items), line)
    case _: source(value, line)

def merge_key(key: Json.Json) -> Bool:
  match key:
    case Json.Obj{(name, Json.Boolean{value}) <> Nil{}}: String.eq(name, "merge") && value
    case _: False{}

@unsafe
def flatten(pairs: List<&2, Json.Json>, +line: U32, merged: List<&2, Json.Json>, own: List<&2, Json.Json>) -> Outcome:
  match pairs:
    case Nil{}: Done{append(Json.Json, List.reverse(&2, Json.Json, merged), List.reverse(&2, Json.Json, own))}
    case Json.Arr{+key <> +value <> Nil{}} <> remaining:
      process(merge_key(key), key, value, line, remaining, merged, own)
    case _: invalid(line)

def process(is_merge: Bool, key: Json.Json, value: Json.Json, +line: U32, pairs: List<&2, Json.Json>,
            merged: List<&2, Json.Json>, own: List<&2, Json.Json>) -> Outcome:
  match is_merge:
    case False{}: flatten(pairs, line, merged, Json.Arr{[key, value]} <> own)
    case True{}:
      do Result<&2, &2, String, List<&2, Json.Json>>:
        included : List<&2, Json.Json> <- merge(value, line)
        flatten(pairs, line, append(Json.Json, List.reverse(&2, Json.Json, included), merged), own)
