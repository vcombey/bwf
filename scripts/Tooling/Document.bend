import Base
import ./Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def get(value: Json.Json, key: String) -> Json.Json:
  Maybe.default(&2, Json.Json, Json.field(value, key), Json.Null{})

def text(value: Json.Json) -> String:
  match value:
    case Json.Str{s}: s
    case _: ""

def strings(xs: List<&2, Json.Json>) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case Json.Str{s} <> rest: s <> strings(rest)
    case _ <> rest: strings(rest)

def items(value: Json.Json) -> List<&2, Json.Json>:
  match value:
    case Json.Arr{xs}: xs
    case _: []

def truth(value: Json.Json) -> Bool:
  match value:
    case Json.Boolean{b}: b
    case _: False{}

def exists(value: Json.Json) -> Bool:
  match value:
    case Json.Null{}: False{}
    case _: True{}

def contains(values: List<&2, Json.Json>, +key: String) -> Bool:
  match values:
    case Nil{}: False{}
    case Json.Str{s} <> rest: String.eq(s, key) || contains(rest, key)
    case _ <> rest: contains(rest, key)

def map2(~A: Data, ~B: Data, ~f: A -> B, xs: List<&2, A>) -> List<&2, B>:
  match xs:
    case Nil{}: []
    case item <> tail: f(item) <> map2(~A, ~B, ~f, tail)

def Fields() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

def put(fields: Fields, +name: String, +value: Json.Json) -> Fields:
  match fields:
    case Nil{}: [(name, value)]
    case (+key, original) <> +rest:
      Lex.select(Fields, String.eq(name, key), _ => (key, value) <> rest, _ => (key, original) <> put(rest, name, value))

def without(fields: Fields, +name: String) -> Fields:
  match fields:
    case Nil{}: []
    case (+key, value) <> +rest:
      Lex.select(Fields, String.eq(name, key), _ => rest, _ => (key, value) <> without(rest, name))
