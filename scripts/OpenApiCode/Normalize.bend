import Base
import ../Tooling/JsonEqual.bend as JsonEqual
import ../Tooling/Decimal.bend as Decimal
import ./Domain.bend as D
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

def annotation(+key: String) -> Bool:
  (String.starts_with(key, "x-") && Bool.not(String.eq(key, "x-bwf-validate-format"))) || D.includes(["description", "title", "example", "examples", "default", "deprecated", "externalDocs", "$comment"], key)

def fields(items: Doc.Fields) -> Doc.Fields:
  match items:
    case Nil{}: []
    case (+key, value) <> rest:
      +tail = fields(rest)
      Text.choose(Doc.Fields, annotation(key), tail, (key, value) <> tail)

def nullable(flag: Maybe<&2, Json.Json>, +xs: Doc.Fields, kind: Maybe<&2, Json.Json>) -> Result<&2, &2, String, Doc.Fields>:
  match flag kind:
    case None{} _: Done{xs}
    case Some{Json.Boolean{True{}}} Some{Json.Str{name}}:
      Done{Doc.put(Doc.without(xs, "nullable"), "type", Json.Arr{[Json.Str{name}, Json.Str{"null"}]})}
    case Some{Json.Boolean{_}} _: Done{Doc.without(xs, "nullable")}
    case _ _: Fail{"Expected boolean nullable"}

def legacy_limit(flag: Json.Json, previous: Maybe<&2, Json.Json>, +xs: Doc.Fields, key: String, +bound: String, low: Bool)
                 -> Result<&2, &2, String, Doc.Fields>:
  match flag previous:
    case Json.Boolean{enabled} Some{Json.Number{+n}}:
      D.result(Doc.Fields, Url.integer(n), Text.choose(Doc.Fields, enabled,
        Doc.put(xs, bound, Json.Number{Decimal.step(n, low)}), xs), key ++ " requires an integer " ++ bound ++ " in OpenAPI 3.0")
    case _ _: Fail{key ++ " requires an integer " ++ bound ++ " in OpenAPI 3.0"}

def checked_bound(value: Result<&2, &2, String, String>, key: String) -> Result<&2, &2, String, String>:
  match value:
    case Done{s}: Done{s}
    case Fail{_}: Fail{"Expected exact integer " ++ key}

def exact_limit(flag: Json.Json, previous: Maybe<&2, Json.Json>, xs: Doc.Fields, +key: String, bound: String, +low: Bool)
                -> Result<&2, &2, String, Doc.Fields>:
  match flag:
    case Json.Number{+n}:
      do Result<&2, &2, String, Doc.Fields>:
        current : String <- checked_bound(D.limit(previous, key), key)
        D.result(Doc.Fields, Url.integer(n),
          Doc.put(xs, bound, Json.Number{D.boundary(current, Decimal.step(n, low), low)}), "Expected exact integer " ++ key)
    case _: Fail{"Expected exact integer " ++ key}

def exclusive(flag: Maybe<&2, Json.Json>, +xs: Doc.Fields, +key: String, +bound: String, +low: Bool, legacy: Bool)
              -> Result<&2, &2, String, Doc.Fields>:
  match flag:
    case None{}: Done{xs}
    case Some{+v}:
      +base = Doc.without(xs, key)
      +prior = Json.get(xs, bound)
      Lex.select(Result<&2, &2, String, Doc.Fields>, legacy, _ => legacy_limit(v, prior, base, key, bound, low),
        _ => exact_limit(v, prior, base, key, bound, low))

def limits(+xs: Doc.Fields, +legacy: Bool) -> Result<&2, &2, String, Doc.Fields>:
  Lex.select(Result<&2, &2, String, Doc.Fields>, String.eq(Doc.text(Doc.get(Json.Obj{xs}, "type")), "integer"), _ =>
    do Result<&2, &2, String, Doc.Fields>:
      +lower : Doc.Fields <- exclusive(Json.get(xs, "exclusiveMinimum"), xs, "exclusiveMinimum", "minimum", True{}, legacy)
      exclusive(Json.get(lower, "exclusiveMaximum"), lower, "exclusiveMaximum", "maximum", False{}, legacy), _ => Done{xs})

def kind(value: Json.Json) -> String:
  match value:
    case Json.Str{_}: "string"
    case Json.Boolean{_}: "boolean"
    case Json.Number{+n}: Text.choose(String, Url.integer(n), "integer", "")
    case _: ""

def homogeneous(items: List<&2, Json.Json>, +name: String) -> Bool:
  match items:
    case Nil{}: True{}
    case x <> rest: String.eq(kind(x), name) && homogeneous(rest, name)

def infer(choices: Json.Json, +xs: Doc.Fields) -> Doc.Fields:
  match choices:
    case Json.Arr{+v <> rest}:
      +label = kind(v)
      Text.choose(Doc.Fields, Bool.not(String.is_empty(label)) && homogeneous(rest, label),
        Doc.put(xs, "type", Json.Str{label}), xs)
    case _: xs

def drop_false(value: Maybe<&2, Json.Json>, xs: Doc.Fields, key: String) -> Doc.Fields:
  match value:
    case Some{Json.Boolean{False{}}}: Doc.without(xs, key)
    case _: xs

def intersect(xs: List<&2, Json.Json>, +value: Json.Json) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case +x <> rest:
      +tail = intersect(rest, value)
      Text.choose(List<&2, Json.Json>, JsonEqual.equal(x, value), x <> tail, tail)

def constant(value: Maybe<&2, Json.Json>, +xs: Doc.Fields, legacy: Bool) -> Doc.Fields:
  match value:
    case None{}: xs
    case Some{+v}:
      +key = Doc.text(Doc.get(Json.Obj{xs}, "type"))
      enum = Maybe.default(&2, Json.Json, Json.get(xs, "enum"), Json.Arr{[v]})
      Text.choose(Doc.Fields, Bool.not(legacy) && D.includes(["string", "integer", "boolean"], key),
        Doc.put(Doc.without(xs, "const"), "enum", Json.Arr{intersect(Doc.items(enum), v)}), xs)

def singular(declared: Maybe<&2, Json.Json>, +xs: Doc.Fields) -> Json.Json:
  match declared:
    case Some{Json.Arr{x <> Nil{}}}: Json.Obj{Doc.put(xs, "type", x)}
    case _: Json.Obj{xs}

def infer_type(field: Maybe<&2, Json.Json>, +xs: Doc.Fields, legacy: Bool) -> Doc.Fields:
  match field:
    case Some{_}: xs
    case None{}:
      +choices = Maybe.default(&2, Json.Json, Json.get(xs, "enum"), Json.Arr{[Doc.get(Json.Obj{xs}, "const")]})
      Lex.select(Doc.Fields, legacy && Bool.not(Maybe.is_some(&2, Json.Json, Json.get(xs, "enum"))), _ => xs, _ => infer(choices, xs))

def normalize(+input: Doc.Fields, +legacy: Bool) -> Result<&2, &2, String, Json.Json>:
  +xs = fields(input)
  do Result<&2, &2, String, Json.Json>:
    +base : Doc.Fields <- Lex.select(Result<&2, &2, String, Doc.Fields>, legacy,
      _ => nullable(Json.get(xs, "nullable"), xs, Json.get(xs, "type")), _ => Done{xs})
    +bounded : Doc.Fields <- limits(base, legacy)
    +inferred : Doc.Fields = infer_type(Json.get(bounded, "type"), bounded, legacy)
    +read : Doc.Fields = drop_false(Json.get(inferred, "readOnly"), inferred, "readOnly")
    +write : Doc.Fields = drop_false(Json.get(read, "writeOnly"), read, "writeOnly")
    +final : Doc.Fields = constant(Json.get(write, "const"), write, legacy)
    return singular(Json.get(final, "type"), final)

def basic(raw: Json.Json, legacy: Bool) -> Result<&2, &2, String, Json.Json>:
  match raw legacy:
    case Json.Boolean{True{}} False{}: Done{Json.Obj{[]}}
    case Json.Obj{xs} v: normalize(xs, v)
    case _ _: Fail{"Unsupported boolean or malformed schema"}
