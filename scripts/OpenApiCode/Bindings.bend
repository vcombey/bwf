import Base
import ./Parameters.bend as Params
import ./Routes.bend as Routes
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Body is Data:
  NoBody{}
  Form{name: String, argument: Bool}
  Payload{item: String, reader: String, media: String, required: Bool}

type Access is Data:
  Public{}
  Session{}
  SignedIn{}
  Visitor{}

def access(name: String) -> Result<&2, &2, String, Access>:
  match name:
    case "public": Done{Public{}}
    case "session": Done{Session{}}
    case "signed-in": Done{SignedIn{}}
    case "visitor": Done{Visitor{}}
    case _: Fail{"Unknown access policy"}

def body(input: Json.Json) -> Result<&2, &2, String, Body>:
  match input:
    case Json.Null{}: Done{NoBody{}}
    case Json.Arr{Json.Str{name} <> Json.Boolean{arg} <> Nil{}}: Done{Form{name, arg}}
    case Json.Arr{Json.Str{item} <> Json.Str{reader} <> Json.Str{media} <> Json.Boolean{required} <> Nil{}}:
      Done{Payload{item, reader, media, required}}
    case _: Fail{"Invalid request body"}

def context(policy: Access) -> String:
  match policy:
    case Public{}: "Controller.Config"
    case Session{}: "Controller.Context"
    case SignedIn{}: "Controller.SignedIn"
    case Visitor{}: "Contract.Visitor"

def context_arg(policy: Access) -> String:
  match policy:
    case Public{}: "config"
    case _: "context"

def argument(include: Bool, name: String) -> List<&2, String>:
  Text.choose(List<&2, String>, include, [name], [])

def body_arg(entity: Body, signature: Bool) -> String:
  match entity:
    case NoBody{}: ""
    case Form{name, argument}: Text.choose(String, argument, Text.choose(String, signature, name, "body"), "")
    case Payload{kind, _, _, required}: Text.choose(String, signature, Params.type_for(kind, required, False{}), "body")

def captures(parameters: List<&2, Params.Parameter>, +index: Nat, +signature: Bool) -> List<&2, String>:
  match parameters:
    case Nil{}: []
    case Params.Parameter{_, _, kind, _, _, required, repeated} <> rest:
      Text.choose(String, signature, Params.type_for(kind, required, repeated), "v" ++ Nat.show(index)) <>
        captures(rest, Nat.add(index, 1n), signature)

def args(+signature: Bool, +policy: Access, path: List<&2, Params.Parameter>, htmx: Bool, negotiated: Bool, query: Bool, headers: Bool,
         entity: Body, +name: String) -> List<&2, String>:
  ctx = Text.choose(String, signature, context(policy), context_arg(policy))
  format = argument(negotiated, Text.choose(String, signature, "@representation:Contract.Representation", "representation"))
  fragment = argument(htmx, Text.choose(String, signature, "Bool", "fragment"))
  q = argument(query, Text.choose(String, signature, name ++ "Query", "query"))
  h = argument(headers, Text.choose(String, signature, name ++ "RequestHeaders", "headers"))
  +b = body_arg(entity, signature)
  ctx <> List.concat(&2, String, [format, fragment, captures(path, 0n, signature), q, h, argument(Bool.not(String.is_empty(b)), b)])

def declarations(names: List<&2, String>, kinds: List<&2, String>) -> List<&2, String>:
  match names kinds:
    case "representation" <> rest _ <> remaining:
      "+representation: Contract.Representation" <> declarations(rest, remaining)
    case name <> rest kind <> remaining: ("+" ++ name ++ ": " ++ kind) <> declarations(rest, remaining)
    case _ _: []

def decoded(kind: String, expression: String, error: String, label: String, inner: String) -> String:
  "Contract.decoded(~" ++ kind ++ ", " ++ expression ++ ", " ++ error ++ ", " ++ label ++ " => " ++ inner ++ ")"

def decode_body(entity: Body, inner: String) -> String:
  match entity:
    case NoBody{}: inner
    case Form{+name, _}: decoded(name, "decode_" ++ name ++ "(fields)", "422", "body", inner)
    case Payload{+kind, reader, media, +required}:
      read = Text.choose(String, required, "read_body_as", "read_optional_body_as")
      decoded(Params.type_for(kind, required, False{}), "Contract." ++ read ++ "(~" ++ kind ++ ", ~" ++ reader
        ++ ", " ++ String.quote(media) ++ ", wire)", "400", "body", inner)

def authenticated(policy: Access, wrapper: String, prefix: String, inner: String) -> String:
  match policy:
    case SignedIn{}: wrapper ++ "(config, wire, session => " ++ prefix ++ "Controller.require_user(session, context => " ++ inner ++ "))"
    case _: wrapper ++ "(config, wire, context => " ++ prefix ++ inner ++ ")"

def authorize(entity: Body, policy: Access, inner: String) -> String:
  match entity policy:
    case Form{_, _} mode: authenticated(mode, "Controller.with_form", "fields => ", inner)
    case Payload{_, _, _, _} SignedIn{}: authenticated(SignedIn{}, "Contract.json_session", "", inner)
    case Payload{_, _, _, _} Session{}: authenticated(Session{}, "Contract.json_session", "", inner)
    case _ Visitor{}: "Contract.with_visitor(config, wire, context => " ++ inner ++ ")"
    case _ Session{}: "Controller.with_session(config, wire, context => " ++ inner ++ ")"
    case _ SignedIn{}: "Controller.with_user(config, wire, context => " ++ inner ++ ")"
    case _ Public{}: inner

def decode_part(enabled: Bool, +kind: String, source: String, label: String, +inner: String) -> String:
  Text.choose(String, enabled, decoded(kind, "decode_" ++ kind ++ "(" ++ source ++ ")", "400", label, inner), inner)

def wrap_response(htmx: Bool, negotiated: Bool, response: String) -> String:
  match htmx negotiated:
    case True{} True{}:
      "Contract.with_representation(wire, +representation => Contract.negotiated_htmx(representation, wire, fragment => " ++ response ++ "))"
    case False{} True{}: "Contract.with_representation(wire, +representation => " ++ response ++ ")"
    case True{} False{}: "+fragment = Contract.fragment_requested(wire)\n  Contract.htmx_response(fragment, " ++ response ++ ")"
    case False{} False{}: response

type Adapter is Data:
  Adapter{handler: String, tag: String, branch: String, policy: String, disabled: String, endpoint: String, watched: String}

def adapter(+symbol: String, +reply: String, +policy: Access, +entity: Body, +path: List<&2, Params.Parameter>,
            +htmx: Bool, +negotiated: Bool, +query: Bool, +headers: Bool) -> Adapter:
  +name = Routes.uppercase_first(symbol)
  +has_path = Bool.not(List.is_empty(&2, Params.Parameter, path))
  +path_type = Text.choose(String, has_path, name ++ "Path", "Unit")
  +response_type = reply ++ Text.choose(String, negotiated, "<representation>", "")
  +kinds = args(True{}, policy, path, htmx, negotiated, query, headers, entity, name)
  +vars = args(False{}, policy, path, htmx, negotiated, query, headers, entity, name)
  +parameters = String.join(kinds, " -> ")
  +arguments = String.join(vars, ", ")
  +signature = parameters ++ " -> IO(" ++ response_type ++ ")"
  +watch = parameters ++ " -> Contract.RefreshPolicy"
  encode = Text.choose(String, negotiated, "result => render_" ++ reply ++ "(representation, result)", "render_" ++ reply)
  capture = Text.choose(String, headers, "False{}", "True{}")
  +apply = "apply_watch_" ++ symbol
  apply_code = "def " ++ apply ++ "(policy: " ++ watch ++ ", handler: " ++ signature ++ ", wire: Http.Request, " ++
    String.join(declarations(vars, kinds), ", ") ++ ") -> IO(Controller.Response):\n  Contract.refresh_with_capture(policy(" ++ arguments ++
    "), wire, " ++ capture ++ ", Contract.finish(" ++ response_type ++ ", handler(" ++ arguments ++ "), " ++ encode ++ "))\n\n"
  call = apply ++ "(policy, handler, wire, " ++ arguments ++ ")"
  with_headers = decode_part(headers, name ++ "RequestHeaders", "Http.request_headers(wire)", "headers",
    authorize(entity, policy, decode_body(entity, call)))
  response = decode_part(query, name ++ "Query", "Http.request_query(wire)", "query", with_headers)
  +run_args = "handler: " ++ signature ++ ", config: Controller.Config, path: " ++ path_type ++ ", request: Http.Request) -> IO(Controller.Response):\n"
  +disabled = String.join(vars, " => ") ++ " => Contract.without_refresh()"
  code = apply_code ++ "def run_watched_" ++ symbol ++ "(policy: " ++ watch ++ ", " ++ run_args ++ Text.choose(String, has_path,
      "  " ++ path_type ++ "{" ++ String.join(captures(path, 0n, False{}), ", ") ++ "} = path\n", "") ++ "  +wire = request\n  "
    ++ wrap_response(htmx, negotiated, response) ++ "\n\ndef run_" ++ symbol ++ "(" ++ run_args ++
      "  run_watched_" ++ symbol ++ "((" ++ disabled ++ "), handler, config, path, request)"
  +tag = "On" ++ name ++ "{}"
  +bind = "Router.bind_runtime(~" ++ path_type ++ ", route_" ++ symbol ++ "(), "
  Adapter{code, "  " ++ tag, "    case " ++ tag ++ ": " ++ signature, "    case " ++ tag ++ ": " ++ watch,
    "    case " ++ tag ++ ": " ++ disabled,
    bind ++ "run_" ++ symbol ++ "(handler(" ++ tag ++ ")))",
    bind ++ "run_watched_" ++ symbol ++ "(watch(" ++ tag ++ "), handler(" ++ tag ++ ")))"}
