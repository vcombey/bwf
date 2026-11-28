import Base
import ../json/Json.bend as Json

def text() -> Json.Json:
  Json.Obj{[("type", Json.Str{"string"})]}

def integer() -> Json.Json:
  Json.Obj{[("type", Json.Str{"integer"})]}

def boolean() -> Json.Json:
  Json.Obj{[("type", Json.Str{"boolean"})]}

def formatted(format: String) -> Json.Json:
  Json.Obj{[("type", Json.Str{"string"}), ("format", Json.Str{format})]}

def array(items: Json.Json) -> Json.Json:
  Json.Obj{[("type", Json.Str{"array"}), ("items", items)]}

def nullable(inner: Json.Json) -> Json.Json:
  Json.Obj{[("anyOf", Json.Arr{[inner, Json.Obj{[("type", Json.Str{"null"})]}]})]}

def strings(xs: List<&2, String>) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case h <> t: Json.Str{h} <> strings(t)

def object(properties: List<&2, Sigma<&2, &2, String, _ => Json.Json>>, required: List<&2, String>) -> Json.Json:
  Json.Obj{[("type", Json.Str{"object"}), ("properties", Json.Obj{properties}), ("required", Json.Arr{strings(required)}), ("additionalProperties", Json.Boolean{False{}})]}
