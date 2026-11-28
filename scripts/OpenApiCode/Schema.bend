import Base
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ./Routes.bend as Routes
import ../../libs/json/Json.bend as Json
import ../../libs/http/Text.bend as Text

type Nullable is Data:
  Nullable{allows_null: Bool, inner: Json.Json}

def null_type(value: Json.Json) -> Bool:
  match value:
    case Json.Obj{("type", Json.Str{"null"}) <> Nil{}}: True{}
    case _: False{}

def nonnull_type(value: Json.Json) -> Bool:
  match value:
    case Json.Str{kind}: Bool.not(String.eq(kind, "null"))
    case _: False{}

def nonnull(items: List<&2, Json.Json>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case Json.Null{} <> rest: nonnull(rest)
    case x <> rest: x <> nonnull(rest)

def enum_branch(values: Maybe<&2, Json.Json>, +fields: Doc.Fields, kind: Json.Json) -> Nullable:
  match values:
    case Some{Json.Arr{+items}}:
      +inner = Doc.put(fields, "type", kind)
      +retained = nonnull(items)
      +has_null = Nat.is_lt(List.length(&2, Json.Json, retained), List.length(&2, Json.Json, items))
      Lex.select(Nullable, has_null && List.is_empty(&2, Json.Json, retained),
        _ => Nullable{False{}, Json.Obj{Doc.put(Doc.without(Doc.without(fields, "enum"), "type"), "type", Json.Str{"null"})}},
        _ => Nullable{has_null, Json.Obj{Doc.put(inner, "enum", Json.Arr{retained})}})
    case _: Nullable{True{}, Json.Obj{Doc.put(fields, "type", kind)}}

def alternatives(fields: Doc.Fields, original: Json.Json) -> Nullable:
  match fields:
    case (+key, Json.Arr{+a <> +b <> Nil{}}) <> Nil{}:
      +inner = Text.choose(Json.Json, null_type(a), b, a)
      +union = String.eq(key, "anyOf") || (String.eq(key, "oneOf") && nonnull_type(Doc.get(inner, "type")))
      Lex.select(Nullable, union && (null_type(a) || null_type(b)), _ => Nullable{True{}, inner}, _ => Nullable{False{}, original})
    case _: Nullable{False{}, original}

def branch(types: Maybe<&2, Json.Json>, +fields: Doc.Fields) -> Nullable:
  match types:
    case Some{Json.Arr{Json.Str{"null"} <> +b <> Nil{}}}:
      Lex.select(Nullable, nonnull_type(b), _ => enum_branch(Json.get(fields, "enum"), fields, b), _ => Nullable{False{}, Json.Obj{fields}})
    case Some{Json.Arr{+a <> Json.Str{"null"} <> Nil{}}}:
      Lex.select(Nullable, nonnull_type(a), _ => enum_branch(Json.get(fields, "enum"), fields, a), _ => Nullable{False{}, Json.Obj{fields}})
    case _: alternatives(fields, Json.Obj{fields})

def nullable(value: Json.Json) -> Nullable:
  match value:
    case Json.Obj{+fields}: branch(Json.get(fields, "type"), fields)
    case _: Nullable{False{}, value}

def describe(item: Nullable) -> Json.Json:
  match item:
    case Nullable{allows, inner}: Json.Arr{[Json.Boolean{allows}, inner]}

def refinement(+name: String, +base: String, +variable: String, condition: String, error: String, +field: String) -> String:
  +result = Routes.result(name)
  +predicate = "valid_" ++ name
  +checked = "checked_" ++ name
  "def " ++ predicate ++ "(+" ++ variable ++ ": " ++ base ++ ") -> Bool:\n  " ++ condition ++
    "\n\ntype " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ field ++ ": " ++ base ++ ", -proof: Url.Proof(" ++ predicate ++ "(" ++ field ++ "))}" ++
    "\n\ndef " ++ checked ++ "(" ++ variable ++ ": " ++ base ++ ", proof: Maybe<&2, Url.Proof(" ++ predicate ++ "(" ++ variable ++ "))>) -> " ++ result ++ ":\n" ++
    "  match proof:\n    case Some{p}: Done{" ++ name ++ "{" ++ variable ++ ", p}}\n    case None{}: Fail{" ++ String.quote(error) ++ "}" ++
    "\n\ndef make_" ++ name ++ "(+" ++ variable ++ ": " ++ base ++ ") -> " ++ result ++ ":\n  " ++
    checked ++ "(" ++ variable ++ ", Url.witness(" ++ predicate ++ "(" ++ variable ++ ")))"
