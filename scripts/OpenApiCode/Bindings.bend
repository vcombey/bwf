import Base
import ./Access.bend as Access
import ./Parameters.bend as Params
import ./Routes.bend as Routes
import ./Live.bend as Live
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Body is Data:
  NoBody{}
  Form{name: String, argument: Bool, detailed: Bool}
  Payload{item: String, reader: String, media: String, required: Bool}

def body(input: Json.Json) -> Result<&2, &2, String, Body>:
  match input:
    case Json.Null{}: Done{NoBody{}}
    case Json.Arr{Json.Str{name} <> Json.Boolean{arg} <> Json.Boolean{detailed} <> Nil{}}: Done{Form{name, arg, detailed}}
    case Json.Arr{Json.Str{item} <> Json.Str{reader} <> Json.Str{media} <> Json.Boolean{required} <> Nil{}}:
      Done{Payload{item, reader, media, required}}
    case _: Fail{"Invalid request body"}

def context_arg(policy: Access.Mode) -> String:
  match policy:
    case Access.Public{}: "config"
    case _: "context"

def page_context(policy: Access.Mode) -> String:
  match policy:
    case Access.Session{}: "Some{context}"
    case Access.SignedIn{}: "Some{signed_in_context(config, context)}"
    case _: "None{}"

def wrapper() -> String:
  "Maybe<&2, Controller.Context> -> Http.Request -> IO(Controller.Response) -> IO(Controller.Response)"

def argument(include: Bool, name: String) -> List<&2, String>:
  Text.choose(List<&2, String>, include, [name], [])

def body_arg(entity: Body, signature: Bool) -> String:
  match entity:
    case NoBody{}: ""
    case Form{+name, argument, detailed}: Text.choose(String, argument, Text.choose(String, signature, Text.choose(String,detailed,"Form.Submission<" ++ name ++ ">",name), "body"), "")
    case Payload{kind, _, _, required}: Text.choose(String, signature, Params.type_for(kind, required, False{}), "body")

def captures(parameters: List<&2, Params.Parameter>, +index: Nat, +signature: Bool) -> List<&2, String>:
  match parameters:
    case Nil{}: []
    case Params.Parameter{_, _, kind, _, _, required, repeated, _} <> rest:
      Text.choose(String, signature, Params.type_for(kind, required, repeated), "v" ++ Nat.show(index)) <>
        captures(rest, Nat.add(index, 1n), signature)

def args(+signature: Bool, +policy: Access.Mode, path: List<&2, Params.Parameter>, htmx: Bool, negotiated: Bool, query: Bool, headers: Bool,
         entity: Body, +name: String) -> List<&2, String>:
  ctx = Text.choose(String, signature, Access.context(policy), context_arg(policy))
  format = argument(negotiated, Text.choose(String, signature, "@representation:Contract.Representation", "representation"))
  fragment = argument(htmx, Text.choose(String, signature, "Bool", "fragment"))
  q = argument(query, Text.choose(String, signature, name ++ "Query", "query"))
  h = argument(headers, Text.choose(String, signature, name ++ "RequestHeaders", "headers"))
  +b = body_arg(entity, signature)
  ctx <> List.concat(&2, String, [format, fragment, captures(path, 0n, signature), q, h, argument(Bool.not(String.is_empty(b)), b)])

def decoded(kind: String, expression: String, error: String, label: String, inner: String) -> String:
  "Contract.decoded(~" ++ kind ++ ", " ++ expression ++ ", " ++ error ++ ", " ++ label ++ " => " ++ inner ++ ")"

def decode_body(entity: Body, inner: String) -> String:
  match entity:
    case NoBody{}: inner
    case Form{+name, _, True{}}: "(body => " ++ inner ++ ")(Form.submission(~" ++ name ++ ", decode_" ++ name ++ ",inspect_" ++ name ++ ",fields))"
    case Form{+name, _, False{}}: decoded(name, "decode_" ++ name ++ "(fields)", "422", "body", inner)
    case Payload{+kind, reader, media, +required}:
      read = Text.choose(String, required, "read_body_as", "read_optional_body_as")
      decoded(Params.type_for(kind, required, False{}), "Contract." ++ read ++ "(~" ++ kind ++ ", ~" ++ reader
        ++ ", " ++ String.quote(media) ++ ", wire)", "400", "body", inner)

def authenticated(policy: Access.Mode, wrapper: String, prefix: String, inner: String) -> String:
  match policy:
    case Access.SignedIn{}: wrapper ++ "(config, wire, session => " ++ prefix ++ "Controller.require_user(session, +context => " ++ inner ++ "))"
    case _: wrapper ++ "(config, wire, +context => " ++ prefix ++ inner ++ ")"

def mutation(method: String) -> Bool:
  List.contains(~String, ~String.eq, ["POST", "PUT", "PATCH", "DELETE"], method)

# Keep the optional-cookie branch in the generated adapter. Applications
# without migrations link the published Contract module directly.
def visitor_write() -> String:
  "def visitor_write(cookie: Maybe<&2,String>, cfg: Controller.Config, wire: Http.Request, next: Contract.Visitor -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  match cookie:\n" ++
  "    case None{}: next(Contract.Visitor{cfg, None{}})\n" ++
  "    case Some{_}: Contract.json_session(cfg, wire, context => next(Contract.visitor(context)))\n\n"

def authorize_access(policy: Access.Mode, mutating: Bool, inner: String) -> String:
  match policy mutating:
    case Access.SignedIn{} True{}: authenticated(Access.SignedIn{}, "Contract.json_session", "", inner)
    case Access.Session{} True{}: authenticated(Access.Session{}, "Contract.json_session", "", inner)
    case Access.Visitor{} True{}: "visitor_write(Cookie.get(wire, \"bwf_session\"), config, wire, context => " ++ inner ++ ")"
    case Access.Visitor{} False{}: "Contract.with_visitor(config, wire, context => " ++ inner ++ ")"
    case Access.Session{} _: "Controller.with_session(config, wire, +context => " ++ inner ++ ")"
    case Access.SignedIn{} _: "Controller.with_user(config, wire, +context => " ++ inner ++ ")"
    case Access.Public{} _: inner

def authorize(entity: Body, policy: Access.Mode, mutating: Bool, inner: String) -> String:
  match entity:
    case Form{_, _, _}: authenticated(policy, "Controller.with_form", "fields => ", inner)
    case Payload{_, _, _, _}: authorize_access(policy, True{}, inner)
    case NoBody{}: authorize_access(policy, mutating, inner)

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
  Adapter{handler: String, tag: String, branch: String, endpoint: String, mcp_endpoint: String}

def live_name(entity: Body) -> String:
  match entity:
    case Form{name,_,_}: name
    case _: ""

def adapter(+method: String, +symbol: String, +reply: String, +policy: Access.Mode, +entity: Body, +path: List<&2, Params.Parameter>,
            +htmx: Bool, +indexed: Bool, +negotiated: Bool, +query: Bool, +headers: Bool, +options: Json.Json, +fields: List<&2,Params.Parameter>, closed: Bool) -> Adapter:
  +live = Doc.exists(Doc.get(options,"live"))
  +name = Routes.uppercase_first(symbol)
  +has_path = Bool.not(List.is_empty(&2, Params.Parameter, path))
  +path_type = Text.choose(String, has_path, name ++ "Path", "Unit")
  +response_type = reply ++ Text.choose(String, indexed, "<representation>", "")
  +kinds = args(True{}, policy, path, htmx, negotiated, query, headers, entity, name)
  +vars = args(False{}, policy, path, htmx, negotiated, query, headers, entity, name)
  +parameters = String.join(kinds, " -> ")
  +arguments = String.join(vars, ", ")
  +model = live_name(entity)
  +extra = List.drop(&2,String,args(True{},policy,path,False{},False{},query,headers,NoBody{},name),1n)
  +pass = String.join(List.drop(&2,String,args(False{},policy,path,False{},False{},query,headers,NoBody{},name),1n),", ")
  +signature = Text.choose(String,live,name ++ "FormHandler",parameters ++ " -> IO(" ++ response_type ++ ")")
  +live_type = String.join(List.append(&2,String,extra,[Live.signature(name,model,Access.context(policy),reply,indexed)])," -> ")
  +decl = Text.choose(String,live,"def " ++ name ++ "FormHandler() -> Type:\n  " ++ live_type ++ "\n\n" ++ Live.controller(name,model,Access.context(policy),reply,extra,indexed),"")
  encode = Text.choose(String, indexed, "result => render_" ++ reply ++ "(representation, result)", "render_" ++ reply)
  call = "wrap(" ++ page_context(policy) ++ ", wire, Contract.finish(" ++ response_type ++ ", handler(" ++ arguments ++ "), " ++ encode ++ "))"
  +mutating = mutation(method)
  with_headers = decode_part(headers, name ++ "RequestHeaders", "Http.request_headers(wire)", "headers",
    Text.choose(String, live, Live.invoke(name,model,Access.context(policy),reply,fields,closed,pass,options,page_context(policy),indexed),
      authorize(entity, policy, mutating, decode_body(entity, call))))
  +response = decode_part(query, name ++ "Query", "Http.request_query(wire)", "query", with_headers)
  +run_args = "handler: " ++ signature ++ ", config: Controller.Config, path: " ++ path_type ++ ", request: Http.Request) -> IO(Controller.Response):\n"
  code = decl ++ "def page_run_" ++ symbol ++ "(wrap: " ++ wrapper() ++ ", " ++ run_args ++ Text.choose(String, has_path,
      "  " ++ path_type ++ "{" ++ String.join(captures(path, 0n, False{}), ", ") ++ "} = path\n", "") ++ "  +config = config\n  +wire = request\n  "
    ++ Text.choose(String,live,response,wrap_response(htmx, negotiated, Text.choose(String, mutating && Bool.not(htmx),
      "Contract.htmx_response(Contract.fragment_requested(wire), " ++ response ++ ")", response))) ++
    "\n\ndef run_" ++ symbol ++ "(" ++ run_args ++ "  page_run_" ++ symbol ++ "(pass_page, handler, config, path, request)"
  +tag = "On" ++ name ++ "{}"
  +bind = "Router.bind_runtime(~" ++ path_type ++ ", route_" ++ symbol ++ "(), "
  +dispatch = "handler(locale," ++ tag ++ ")))"
  pattern = "Route.pattern_of(" ++ path_type ++ ", route_" ++ symbol ++ "())"
  Adapter{code, "  " ++ tag, "    case " ++ tag ++ ": " ++ Text.choose(String,live,live_type,signature),
    bind ++ "page_run_" ++ symbol ++ "(wrap(locale, " ++ pattern ++ "), " ++ dispatch,
    bind ++ "run_" ++ symbol ++ "(" ++ dispatch}
