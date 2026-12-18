import Base
import ./Contract.bend as Contract
import ./Controller.bend as Controller
import ./Route.bend as Route
import ./Router.bend as Router
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/json/CheckedJson.bend as CheckedJson

type ExposedTool is Type:
  McpOperation{name: String, descriptor: String, endpoint: Router.Endpoint}

def field(value: Json.Json, key: String) -> Json.Json:
  Maybe.default(&2, Json.Json, Json.field(value, key), Json.Null{})

def string(value: Json.Json) -> String:
  match value:
    case Json.Str{text}: text
    case _: ""

def items(value: Json.Json) -> List<&2, Json.Json>:
  match value:
    case Json.Arr{values}: values
    case _: []

def keys(value: Json.Json) -> List<&2, String>:
  match value:
    case Json.Obj{Nil{}}: []
    case Json.Obj{(name, _) <> rest}: name <> keys(Json.Obj{rest})
    case _: []

def parsed_json(decoded: Result<&2, &2, String, Json.Json>) -> Json.Json:
  match decoded:
    case Done{parsed}: parsed
    case Fail{_}: Json.Null{}

def media_type(parts: String & String) -> String:
  (kind, _) = parts
  String.to_lower(String.trim(kind))

def media(value: Maybe<&2, String>) -> String:
  media_type(Text.split_first(Text.value_or(value, ""), ';'))

def scalar(name: String, kind: String, value: Json.Json) -> Result<&2, &2, String, String>:
  match kind value:
    case "string" Json.Str{text}: Done{text}
    case "integer" Json.Number{lexeme}: Contract.json_integer(Json.Number{lexeme})
    case "number" Json.Number{lexeme}: Done{lexeme}
    case "boolean" Json.Boolean{True{}}: Done{"true"}
    case "boolean" Json.Boolean{False{}}: Done{"false"}
    case _ _: Fail{"Invalid argument " ++ name}

def parameter_values(+name: String, +kind: String, xs: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Text.Field>>:
  match xs:
    case Nil{}: Done{[]}
    case value <> rest:
      do Result<&2, &2, String, List<&2, Text.Field>>:
        raw : String <- scalar(name, kind, value)
        tail : List<&2, Text.Field> <- parameter_values(name, kind, rest)
        return Text.Field{name, raw} <> tail

def parameter(value: Maybe<&2, Json.Json>, repeated: Bool, +name: String, loc: String, kind: String, required: Bool) -> Result<&2, &2, String, List<&2, Text.Field>>:
  match value repeated:
    case None{} _: Text.choose(Result<&2, &2, String, List<&2, Text.Field>>, required, Fail{"Missing argument " ++ name}, Done{[]})
    case Some{Json.Arr{xs}} True{}: parameter_values(name, kind, xs)
    case Some{_} True{}: Fail{"Expected array for " ++ name}
    case Some{item} False{}:
      do Result<&2, &2, String, List<&2, Text.Field>>:
        +raw : String <- scalar(name, kind, item)
        +header : Bool = String.eq(loc, "header")
        Text.choose(Result<&2, &2, String, List<&2, Text.Field>>, Bool.not(header) || Http.safe_value(raw),
          Done{[Text.Field{Text.choose(String, header, String.to_lower(name), name), raw}]}, Fail{"Invalid header argument " ++ name})

type Parameters is Data:
  Parameters{path: List<&2, Text.Field>, query: List<&2, Text.Field>, headers: List<&2, Text.Field>}

type Invocation is Data:
  Invocation{request: Http.Request, captures: List<&2, Text.Field>}

def add_params(location: String, fields: List<&2, Text.Field>, rest: Parameters) -> Parameters:
  match location rest:
    case "path" Parameters{path, query, headers}: Parameters{List.append(&2, Text.Field, fields, path), query, headers}
    case "query" Parameters{path, query, headers}: Parameters{path, List.append(&2, Text.Field, fields, query), headers}
    case _ Parameters{path, query, headers}: Parameters{path, query, List.append(&2, Text.Field, fields, headers)}

def parameters(xs: List<&2, Json.Json>, +args: Json.Json) -> Result<&2, &2, String, Parameters>:
  match xs:
    case Nil{}: Done{Parameters{[], [], []}}
    case Json.Arr{Json.Str{+name} <> Json.Str{+location} <> Json.Str{kind} <> Json.Boolean{repeated} <> Json.Boolean{required} <> Nil{}} <> tail:
      do Result<&2, &2, String, Parameters>:
        fields : List<&2, Text.Field> <- parameter(Json.field(args, name), repeated, name, location, kind, required)
        rest : Parameters <- parameters(tail, args)
        return add_params(location, fields, rest)
    case _: Fail{"Invalid tool descriptor"}

def form_field(kind: String, +name: String, item: Json.Json) -> Result<&2, &2, String, List<&2, String>>:
  match kind:
    case "": Done{[]}
    case _:
      do Result<&2, &2, String, List<&2, String>>:
        value : String <- scalar(name, kind, item)
        return [Text.encode(name) ++ "=" ++ Text.encode(value)]

def form_fields(xs: List<&2, Sigma<&2, &2, String, _ => Json.Json>>, +schema: Json.Json) -> Result<&2, &2, String, List<&2, String>>:
  match xs:
    case Nil{}: Done{[]}
    case (+name, item) <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        pair : List<&2, String> <- form_field(string(field(field(schema, name), "type")), name, item)
        tail : List<&2, String> <- form_fields(rest, schema)
        return List.append(&2, String, pair, tail)

def closed_object(flag: Json.Json) -> Bool:
  match flag:
    case Json.Boolean{False{}}: True{}
    case _: False{}

def form_body(value: Json.Json, +schema: Json.Json) -> Result<&2, &2, String, String>:
  match value:
    case Json.Obj{+fields}:
      do Result<&2, &2, String, String>:
        +properties : Json.Json = field(schema, "properties")
        _ : Unit <- Contract.check_object(Json.Obj{fields}, keys(properties), closed_object(field(schema, "additionalProperties")))
        pairs : List<&2, String> <- form_fields(fields, properties)
        return String.join(pairs, "&")
    case _: Fail{"Expected a form object for body"}

def body(kind: String, value: Maybe<&2, Json.Json>, schema: Json.Json) -> Result<&2, &2, String, String>:
  match kind value:
    case "" _: Done{""}
    case _ None{}: Done{""}
    case "application/x-www-form-urlencoded" Some{item}: form_body(item, field(field(schema, "properties"), "body"))
    case _ Some{item}: CheckedJson.render(item)

def header_field(header: Maybe<&2, String>, name: String) -> List<&2, Text.Field>:
  match header:
    case None{}: []
    case Some{value}: [Text.Field{name, value}]

def forwarded_headers(+wire: Http.Request) -> List<&2, Text.Field>:
  List.append(&2, Text.Field, header_field(Http.header(wire, "cookie"), "cookie"), header_field(Http.header(wire, "x-csrf-token"), "x-csrf-token"))

def required_body(xs: List<&2, Json.Json>) -> Bool:
  match xs:
    case Nil{}: False{}
    case Json.Str{"body"} <> _: True{}
    case _ <> rest: required_body(rest)

def route_request(method: String, pattern: String, kind: String, payload: String, decoded: Parameters, wire: Http.Request) -> Result<&2, &2, String, Invocation>:
  Parameters{+captures, query, headers} = decoded
  do Result<&2, &2, String, Invocation>:
    path : List<&2, String> <- Route.segments(String.split(pattern, '/'), captures)
    request_headers : List<&2, Text.Field> = Text.Field{"accept", "application/json"} <>
      Text.Field{"content-type", kind} <>
      List.append(&2, Text.Field, headers, forwarded_headers(wire))
    return Invocation{Http.Request{method, String.join(path, "/"), query, request_headers, payload}, captures}

def target(method: String, pattern: String, +spec: Json.Json, +args: Json.Json, wire: Http.Request) -> Result<&2, &2, String, Invocation>:
  do Result<&2, &2, String, Invocation>:
    +schema : Json.Json = field(field(spec, "tool"), "inputSchema")
    _ : Unit <- Contract.check_object(args, keys(field(schema, "properties")), True{})
    decoded : Parameters <- parameters(items(field(spec, "parameters")), args)
    +kind : String = string(field(spec, "media"))
    +content : Maybe<&2, Json.Json> = Json.field(args, "body")
    _ : Unit <- Text.choose(Result<&2, &2, String, Unit>,
      Bool.not(String.is_empty(kind)) && required_body(items(field(schema, "required"))) && Bool.not(Maybe.is_some(&2, Json.Json, content)),
      Fail{"Missing argument body"}, Done{Unit{}})
    payload : String <- body(kind, content, schema)
    route_request(method, pattern, kind, payload, decoded, wire)

def encoded(status: U32, rendered: Result<&2, &2, String, String>) -> Http.Response:
  match rendered:
    case Done{text}: Http.with_header("Cache-Control", "no-store", Http.json(status, text))
    case Fail{_}: Http.json(500, "{\"jsonrpc\":\"2.0\",\"id\":null,\"error\":{\"code\":-32603,\"message\":\"Internal error\"}}")

def envelope(id: Json.Json, key: String, value: Json.Json) -> Json.Json:
  Json.Obj{[("jsonrpc", Json.Str{"2.0"}), ("id", id), (key, value)]}

def result(id: Json.Json, value: Json.Json) -> Controller.Response:
  Controller.raw(encoded(200, CheckedJson.render(envelope(id, "result", value))))

def error(status: U32, id: Json.Json, code: String, message: String) -> Controller.Response:
  Controller.raw(encoded(status, CheckedJson.render(envelope(id, "error", Json.Obj{[("code", Json.Number{code}), ("message", Json.Str{message})]}))))

def text_block(text: String) -> Json.Json:
  Json.Arr{[Json.Obj{[("type", Json.Str{"text"}), ("text", Json.Str{text})]}]}

def tool_error(id: Json.Json, message: String) -> Controller.Response:
  result(id, Json.Obj{[("isError", Json.Boolean{True{}}), ("content", text_block(message))]})

def tool_success(id: Json.Json, +value: Json.Json, text: String) -> Controller.Response:
  match value:
    case Json.Obj{_}: result(id, Json.Obj{[("content", text_block(text)), ("structuredContent", value)]})
    case _: result(id, Json.Obj{[("content", text_block(text))]})

def response_media(headers: List<&2, Text.Field>) -> String:
  match headers:
    case Nil{}: ""
    case Text.Field{name, value} <> tail:
      Text.choose(String, String.eq(String.to_lower(name), "content-type"), media(Some{value}), response_media(tail))

def json_media(+kind: String) -> Bool:
  String.eq(kind, "application/json") || String.starts_with(kind, "application/") && String.ends_with(kind, "+json")

def tool_json(id: Json.Json, response: Result<&2, &2, String, Json.Json>, payload: String) -> Controller.Response:
  match response:
    case Done{data}: tool_success(id, data, payload)
    case Fail{_}: tool_error(id, "Operation returned invalid JSON")

def http_result(success: Bool, json: Bool, +id: Json.Json, status: U32, +payload: String) -> Controller.Response:
  match success json:
    case True{} True{}: tool_json(id, Json.parse(payload), payload)
    case True{} False{}: result(id, Json.Obj{[("content", text_block(payload))]})
    case False{} _: tool_error(id, "Operation returned HTTP " ++ U32.show(status))

def response_result(id: Json.Json, response: Http.Response) -> Controller.Response:
  Http.Response{+status, headers, +payload} = response
  http_result(U32.is_ge(status, 200) && U32.is_lt(status, 300), json_media(response_media(headers)), id, status, payload)

def invoke(id: Json.Json, action: Maybe<&1, Unit -> IO(Controller.Response)>) -> IO(Controller.Response):
  match action:
    case None{}: IO.pure(Controller.Response, tool_error(id, "Invalid path arguments"))
    case Some{run}:
      do IO<Controller.Response>:
        output : Controller.Response <- run(Unit{})
        return response_result(id, Controller.finish(~(page => page), output))

def adapted(id: Json.Json, config: Controller.Config, prepare: Controller.Config -> List<&2, Text.Field> -> Http.Request -> Maybe<&1, Unit -> IO(Controller.Response)>,
            wire: Result<&2, &2, String, Invocation>) -> IO(Controller.Response):
  match wire:
    case Fail{message}: IO.pure(Controller.Response, tool_error(id, message))
    case Done{Invocation{request, captures}}: invoke(id, prepare(config, captures, request))

def dispatch_tool(id: Json.Json, config: Controller.Config, wire: Http.Request, args: Json.Json, metadata: String, target_endpoint: Router.Endpoint) -> IO(Controller.Response):
  match target_endpoint:
    case Router.CheckedEndpoint{method, pattern, prepare}:
      adapted(id, config, prepare, target(method, pattern, parsed_json(Json.parse(metadata)), args, wire))
    case Router.Endpoint{_, _, _}: IO.pure(Controller.Response, tool_error(id, "Invalid tool endpoint"))

def call(+id: Json.Json, +config: Controller.Config, +wire: Http.Request, +name: String, +args: Json.Json, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  match tools:
    case Nil{}: IO.pure(Controller.Response, error(200, id, "-32602", "Unknown tool"))
    case McpOperation{candidate, schema, target_endpoint} <> rest:
      Text.choose(IO(Controller.Response), String.eq(name, candidate), dispatch_tool(id, config, wire, args, schema, target_endpoint),
        call(id, config, wire, name, args, rest))

def catalog(tools: List<&1, ExposedTool>) -> List<&2, Json.Json>:
  match tools:
    case Nil{}: []
    case McpOperation{_, schema, _} <> rest: field(parsed_json(Json.parse(schema)), "tool") <> catalog(rest)

def protocol() -> String:
  "2025-06-18"

def perform(+id: Json.Json, method: String, +params: Json.Json, title: String, version: String, config: Controller.Config, wire: Http.Request, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  match method:
    case "initialize": IO.pure(Controller.Response, result(id, Json.Obj{[("protocolVersion", Json.Str{protocol()}),
      ("capabilities", Json.Obj{[("tools", Json.Obj{[]})]}), ("serverInfo", Json.Obj{[("name", Json.Str{title}), ("version", Json.Str{version})]})]}))
    case "ping": IO.pure(Controller.Response, result(id, Json.Obj{[]}))
    case "tools/list": IO.pure(Controller.Response, result(id, Json.Obj{[("tools", Json.Arr{catalog(tools)})]}))
    case "tools/call":
      call(id, config, wire, string(field(params, "name")), Maybe.default(&2, Json.Json, Json.field(params, "arguments"), Json.Obj{[]}), tools)
    case _: IO.pure(Controller.Response, error(200, id, "-32601", "Method not found"))

def identified(id: Maybe<&2, Json.Json>, method: String, params: Json.Json, title: String, version: String, config: Controller.Config, wire: Http.Request, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  match id:
    case None{}: IO.pure(Controller.Response, Controller.raw(Http.Response{202, [], ""}))
    case Some{Json.Str{id}}: perform(Json.Str{id}, method, params, title, version, config, wire, tools)
    case Some{Json.Number{id}}: perform(Json.Number{id}, method, params, title, version, config, wire, tools)
    case _: IO.pure(Controller.Response, error(400, Json.Null{}, "-32600", "Invalid request ID"))

def rpc_message(valid: Result<&2, &2, String, Unit>, rpc: Json.Json, method: Json.Json, +request: Json.Json, title: String, version: String, config: Controller.Config, wire: Http.Request, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  match valid rpc method:
    case Done{_} Json.Str{"2.0"} Json.Str{method}:
      identified(Json.field(request, "id"), method, field(request, "params"), title, version, config, wire, tools)
    case _ _ _: IO.pure(Controller.Response, error(400, Json.Null{}, "-32600", "Invalid request"))

def supported(value: Accept.Score) -> Bool:
  Accept.Score{_, q} = value
  U32.is_gt(q, 0)

def accepts_json(values: List<&2, String>) -> Bool:
  match values:
    case Nil{}: True{}
    case values:
      supported(Accept.score(Accept.ranges(Accept.split(String.join(values, ","), ',')), "application/json", "application/*", Accept.Score{0, 0}))

def parsed(value: Result<&2, &2, String, Json.Json>, title: String, version: String, config: Controller.Config, wire: Http.Request, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  match value:
    case Done{+request}: rpc_message(Contract.check_object(request, [], False{}), field(request, "jsonrpc"), field(request, "method"), request, title, version, config, wire, tools)
    case Fail{_}: IO.pure(Controller.Response, error(400, Json.Null{}, "-32700", "Parse error"))

def transport(origin: Bool, content: Bool, accept: Bool, compatible: Bool, title: String, version: String, config: Controller.Config, +wire: Http.Request, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  match origin content accept compatible:
    case True{} _ _ _: IO.pure(Controller.Response, error(403, Json.Null{}, "-32600", "Origin is not allowed"))
    case _ False{} _ _: IO.pure(Controller.Response, error(415, Json.Null{}, "-32600", "Expected application/json"))
    case _ _ False{} _: IO.pure(Controller.Response, error(406, Json.Null{}, "-32600", "Expected Accept for application/json"))
    case _ _ _ False{}: IO.pure(Controller.Response, error(400, Json.Null{}, "-32600", "Unsupported MCP protocol version"))
    case _ _ _ _:
      parsed(Json.parse(Http.request_body(wire)), title, version, config, wire, tools)

def serve(title: String, version: String, config: Controller.Config, +wire: Http.Request, tools: List<&1, ExposedTool>) -> IO(Controller.Response):
  transport(Maybe.is_some(&2, String, Http.header(wire, "origin")), String.eq(media(Http.header(wire, "content-type")), "application/json"),
    accepts_json(Accept.values(Http.request_headers(wire))), String.eq(Text.value_or(Http.header(wire, "mcp-protocol-version"), protocol()), protocol()),
    title, version, config, wire, tools)

def endpoint(tools: List<&1, ExposedTool>, title: String, version: String) -> Router.Endpoint:
  Router.Endpoint{"POST", "/mcp", config => captures => request => serve(title, version, config, request, tools)}
