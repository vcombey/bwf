import Base
import ../Tooling/Document.bend as Doc
import ./Domain.bend as D
import ./Normalize.bend as Normalize
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# JSON Pointer decodes ~1 before ~0. Consuming both characters prevents a second expansion.
def unescape(text: String) -> String:
  match text:
    case SCon{'~', SCon{'1', tail}}: SCon{'/', unescape(tail)}
    case SCon{'~', SCon{'0', tail}}: SCon{'~', unescape(tail)}
    case SCon{c, tail}: SCon{c, unescape(tail)}
    case SNil{}: ""

def segments(keys: List<&2, String>) -> List<&2, Json.Json>:
  match keys:
    case Nil{}: []
    case key <> rest: Json.Str{unescape(key)} <> segments(rest)

def allowed(fields: Doc.Fields) -> Bool:
  match fields:
    case Nil{}: True{}
    case (key, _) <> tail: D.includes(["$ref", "description", "summary"], key) && allowed(tail)

def target(ref: Json.Json, legacy: Bool, fields: Doc.Fields) -> Result<&2, &2, String, Json.Json>:
  match ref:
    case Json.Str{+text}:
      do Result<&2, &2, String, Json.Json>:
        _ : Unit <- D.result(Unit, String.starts_with(text, "#/") && (legacy || allowed(fields)), Unit{},
          "Unsupported or circular reference " ++ text)
        path : String <- Text.decode(String.drop(text, 2n), False{})
        return Json.Arr{[Json.Str{text}, Json.Arr{segments(String.split(path, '/'))}]}
    case _: Fail{"Expected a local reference string"}

def closed(raw: Json.Json) -> Result<&2, &2, String, Json.Json>:
  Done{Json.Arr{[Json.Null{}, raw]}}

@unsafe
def single(shape: Doc.Fields, +raw: Json.Json, legacy: Bool) -> Result<&2, &2, String, Json.Json>:
  match shape:
    case (key, Json.Arr{item <> Nil{}}) <> Nil{}:
      Lex.select(Result<&2, &2, String, Json.Json>, D.includes(["allOf", "oneOf", "anyOf"], key),
        _ => resolve(item, legacy), _ => closed(raw))
    case _: closed(raw)

def object(legacy: Bool, nullable: Maybe<&2, Json.Json>, kind: Maybe<&2, Json.Json>, fields: Doc.Fields)
          -> Result<&2, &2, String, Json.Json>:
  match legacy nullable kind:
    case True{} Some{Json.Boolean{_}} None{}:
      +retained = Doc.without(fields, "nullable")
      single(Normalize.fields(retained), Json.Obj{retained}, legacy)
    case True{} Some{_} None{}: Fail{"Expected boolean nullable"}
    case _ _ _:
      +all = fields
      single(Normalize.fields(all), Json.Obj{all}, legacy)

def node(ref: Maybe<&2, Json.Json>, +fields: Doc.Fields, legacy: Bool) -> Result<&2, &2, String, Json.Json>:
  match ref:
    case Some{value}: target(value, legacy, fields)
    case None{}: object(legacy, Json.get(fields, "nullable"), Json.get(fields, "type"), fields)

def resolve(raw: Json.Json, legacy: Bool) -> Result<&2, &2, String, Json.Json>:
  match raw:
    case Json.Obj{+xs}: node(Json.get(xs, "$ref"), xs, legacy)
    case _: closed(raw)
