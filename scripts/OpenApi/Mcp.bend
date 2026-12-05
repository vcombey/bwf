import Base
import ./Parameters.bend as P
import ./Responses.bend as Responses
import ./Session.bend as S
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def name_chars(name: String) -> Bool:
  match name:
    case SNil{}: True{}
    case SCon{c, rest}: String.contains("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-", Char.show(c)) && name_chars(rest)

def describe(schema: Json.Json, description: Json.Json) -> Json.Json:
  match schema description:
    case Json.Obj{fields} Json.Str{SCon{c, rest}}: Json.Obj{Doc.put(fields, "description", Json.Str{SCon{c, rest}})}
    case value _: value

def fallback(value: Maybe<&2, Json.Json>) -> Json.Json:
  Maybe.default(&2, Json.Json, value, S.empty())

@unsafe
def schemas(xs: List<&2, Json.Json>) -> S.Job<List<&2, Json.Json>>:
  match xs:
    case Nil{}: S.Job.pure(List<&2, Json.Json>, [])
    case item <> rest:
      do S.Job<List<&2, Json.Json>>:
        output : Json.Json <- schema(item)
        tail : List<&2, Json.Json> <- schemas(rest)
        return output <> tail

@unsafe
def properties(xs: Doc.Fields) -> S.Job<Doc.Fields>:
  match xs:
    case Nil{}: S.Job.pure(Doc.Fields, [])
    case (name, value) <> rest:
      do S.Job<Doc.Fields>:
        output : Json.Json <- schema(value)
        tail : Doc.Fields <- properties(rest)
        return (name, output) <> tail

@unsafe
def keyword(+key: String, +value: Json.Json) -> S.Job<Json.Json>:
  match key value:
    case "properties" Json.Obj{fields}:
      do S.Job<Json.Json>:
        result : Doc.Fields <- properties(fields)
        return Json.Obj{result}
    case "items" _: schema(value)
    case "additionalProperties" Json.Obj{_}: schema(value)
    case _ Json.Arr{items}:
      Lex.select(S.Job<Json.Json>, S.contains(["anyOf", "oneOf", "allOf"], key),
        _ => do S.Job<Json.Json>:
          result : List<&2, Json.Json> <- schemas(items)
          return Json.Arr{result}, _ => S.Job.pure(Json.Json, value))
    case _ _: S.Job.pure(Json.Json, value)

@unsafe
def keywords(xs: Doc.Fields) -> S.Job<Doc.Fields>:
  match xs:
    case Nil{}: S.Job.pure(Doc.Fields, [])
    case (+key, value) <> rest:
      do S.Job<Doc.Fields>:
        output : Json.Json <- keyword(key, value)
        tail : Doc.Fields <- keywords(rest)
        return (key, output) <> tail

@unsafe
def schema(raw: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    +node : Json.Json <- S.resolve("schema", raw)
    fields : Doc.Fields <- keywords(S.fields(S.at(node, 1n)))
    return describe(Json.Obj{fields}, S.at(node, 2n))

type Inputs is Data:
  Inputs{properties: Doc.Fields, required: List<&2, Json.Json>, parameters: List<&2, Json.Json>}

def add(+name: String, value: Json.Json, is_required: Bool, inputs: Inputs) -> Inputs:
  Inputs{props, +required, params} = inputs
  Inputs{(name, value) <> props, Text.choose(List<&2, Json.Json>, is_required, Json.Str{name} <> required, required), params}

def unsafe_header(name: String) -> Bool:
  S.contains(["authorization", "cookie", "x-csrf-token", "host", "origin", "content-length", "transfer-encoding", "connection"], String.to_lower(name))

def parameters(xs: Doc.Fields, +op: String, +inputs: Inputs) -> S.Job<Inputs>:
  match xs:
    case Nil{}: S.Job.pure(Inputs, inputs)
    case (_, +param) <> +rest:
      Inputs{+props, +req, +metadata} = inputs
      +name = S.string(param, "name")
      +loc = S.string(param, "in")
      +hdr = String.eq(loc, "header")
      +required = Doc.truth(Doc.get(param, "required"))
      Lex.select(S.Job<Inputs>, hdr && S.contains(["accept", "content-type", "authorization"], String.to_lower(name)),
        _ => parameters(rest, op, Inputs{props, req, metadata}), _ =>
          do S.Job<Inputs>:
            S.require(Bool.not(hdr && unsafe_header(name)), op ++ ": unsupported MCP header argument " ++ name)
            S.require(Bool.not(S.contains(S.keys(props), name)), op ++ ": duplicate MCP argument " ++ name)
            +shape : Json.Json <- schema(Doc.get(param, "schema"))
            +array : Bool = String.eq(S.string(shape, "type"), "array")
            +kind : String = S.string(Text.choose(Json.Json, array, Doc.get(shape, "items"), shape), "type")
            S.require(S.contains(["string", "integer", "number", "boolean"], kind), op ++ ": unsupported MCP parameter schema for " ++ name)
            next : Inputs = add(name, describe(shape, Doc.get(param, "description")), required, Inputs{props, req,
              Json.Arr{[Json.Str{name}, Json.Str{loc}, Json.Str{kind}, Json.Boolean{array}, Json.Boolean{required}]} <> metadata})
            parameters(rest, op, next))

def request_body(pairs: Doc.Fields, +body: Json.Json, +op: String, inputs: Inputs) -> S.Job<Inputs>:
  match pairs inputs:
    case Nil{} value: S.Job.pure(Inputs, value)
    case (media, item) <> Nil{} Inputs{+props, req, params}:
      do S.Job<Inputs>:
        S.require(Bool.not(S.contains(S.keys(props), "body")), op ++ ": duplicate MCP argument body")
        +shape : Json.Json <- schema(fallback(Json.field(item, "schema")))
        S.require(Bool.not(String.eq(media, "application/x-www-form-urlencoded") &&
          S.contains(S.keys(S.fields(Doc.get(shape, "properties"))), "_csrf")), op ++ ": unsupported MCP form argument _csrf")
        return add("body", describe(shape, Doc.get(body, "description")), Doc.truth(Doc.get(body, "required")), Inputs{props, req, params})
    case _ _: S.fail(Inputs, op ++ ": expected one MCP request media type")

def media_schema(xs: Doc.Fields) -> Maybe<&2, Json.Json>:
  match xs:
    case Nil{}: None{}
    case (media, item) <> rest:
      Text.choose(Maybe<&2, Json.Json>, Responses.json_media(media), Some{fallback(Json.field(item, "schema"))}, media_schema(rest))

def success(xs: Doc.Fields) -> S.Job<List<&2, Maybe<&2, Json.Json>>>:
  match xs:
    case Nil{}: S.Job.pure(List<&2, Maybe<&2, Json.Json>>, [])
    case (code, response) <> +rest:
      Lex.select(S.Job<List<&2, Maybe<&2, Json.Json>>>, String.starts_with(code, "2"), _ =>
        do S.Job<List<&2, Maybe<&2, Json.Json>>>:
          value : Json.Json <- P.resolved(response)
          tail : List<&2, Maybe<&2, Json.Json>> <- success(rest)
          return media_schema(S.fields(Doc.get(value, "content"))) <> tail, _ => success(rest))

def has_json(rows: List<&2, Maybe<&2, Json.Json>>) -> Bool:
  match rows:
    case Nil{}: False{}
    case Some{_} <> _: True{}
    case None{} <> rest: has_json(rest)

def output(rows: List<&2, Maybe<&2, Json.Json>>, fallback_response: Bool) -> S.Job<Doc.Fields>:
  match rows fallback_response:
    case Some{raw} <> Nil{} False{}:
      do S.Job<Doc.Fields>:
        +shape : Json.Json <- schema(raw)
        return Text.choose(Doc.Fields, String.eq(S.string(shape, "type"), "object"), [("outputSchema", shape)], [])
    case _ _: S.Job.pure(Doc.Fields, [])

def media_name(xs: Doc.Fields) -> String:
  match xs:
    case (media, _) <> _: String.to_lower(media)
    case Nil{}: ""

def tool(+spec: Json.Json, name: String, media: String, inputs: Inputs, output: Doc.Fields) -> Json.Json:
  Inputs{properties, required, metadata} = inputs
  +summary = S.string(spec, "summary")
  input : Json.Json = Json.Obj{[("type", Json.Str{"object"}), ("properties", Json.Obj{properties}),
    ("required", Json.Arr{required}), ("additionalProperties", Json.Boolean{False{}})]}
  entry : Json.Json = Json.Obj{("name", Json.Str{name}) <> ("description", Json.Str{Text.choose(String,
    String.is_empty(summary), S.string(spec, "description"), summary)}) <> ("inputSchema", input) <> output}
  Json.Obj{[("tool", entry), ("parameters", Json.Arr{metadata}), ("media", Json.Str{media})]}

def metadata(+spec: Json.Json, +op: String, +method: String, params: Doc.Fields, +body: Json.Json) -> S.Job<Json.Json>:
  +name = S.string(spec, "operationId")
  +responses = Doc.get(spec, "responses")
  do S.Job<Json.Json>:
    S.require(Nat.is_le(String.length(name), 128n) && name_chars(name), op ++ ": invalid MCP tool name")
    S.require(S.contains(["GET", "QUERY", "POST", "PUT", "PATCH", "DELETE"], method), op ++ ": unsupported MCP method")
    +rows : List<&2, Maybe<&2, Json.Json>> <- success(S.fields(responses))
    S.require(has_json(rows), op ++ ": x-bwf-mcp requires a JSON success response")
    inputs : Inputs <- parameters(params, op, Inputs{[], [], []})
    all : Inputs <- request_body(S.fields(Doc.get(body, "content")), body, op, inputs)
    schema_fields : Doc.Fields <- output(rows, Doc.exists(Doc.get(responses, "default")))
    S.save("mcp", op, Json.Boolean{True{}})
    return tool(spec, name, media_name(S.fields(Doc.get(body, "content"))), all, schema_fields)

def opted_in(enabled: Maybe<&2, Json.Json>, spec: Json.Json, op: String, method: String, params: Doc.Fields, body: Json.Json) -> S.Job<Json.Json>:
  match enabled:
    case None{}: S.Job.pure(Json.Json, Json.Null{})
    case Some{Json.Boolean{False{}}}: S.Job.pure(Json.Json, Json.Null{})
    case Some{Json.Boolean{True{}}}: metadata(spec, op, method, params, body)
    case Some{_}: S.fail(Json.Json, op ++ ": x-bwf-mcp must be a boolean")

def project(+spec: Json.Json, op: String, method: String, params: Doc.Fields, body: Json.Json) -> S.Job<Json.Json>:
  opted_in(Json.field(spec, "x-bwf-mcp"), spec, op, method, params, body)
