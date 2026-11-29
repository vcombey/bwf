import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text

# The native scheduler selects one dirty subscription at a time on this socket.
# An empty descriptor signals disconnect. Each action uses the authenticated HTTP headers.
def exchange(socket: Socket, operation: U32, a: String, b: String, c: String, d: String) -> IO(Socket & String):
  import "./effs/exchange.c"
  import "./effs/exchange.js"

def header(request: Http.Request, name: String) -> String:
  Text.value_or(Http.header(request, name), "")

def upgrade_token(s: String) -> Bool:
  String.eq(String.to_lower(String.trim(s)), "upgrade")

def closed(result: Socket & String) -> IO(Unit):
  (socket, _) = result
  Socket.close(socket)

def end(socket: Socket, code: U32) -> IO(Unit):
  do IO<Unit>:
    result : Socket & String <- exchange(socket, code, "", "", "", "")
    closed(result)

def deliver(socket: Socket, response: Http.Response) -> IO(Socket & String):
  Http.Response{+status, +fields, body} = response
  +hash = Text.value_or(Text.lookup(fields, "X-Bwf-Snapshot"), "")
  session_changed = Bool.not(Maybe.is_none(&2, String, Text.lookup(fields, "Set-Cookie"))) ||
    U32.is_eq(status, 401) || U32.is_eq(status, 403) || U32.is_eq(status, 303) ||
    Bool.not(Maybe.is_none(&2, String, Text.lookup(fields, "HX-Redirect")))
  ok = U32.is_eq(status, 200) && Bool.not(String.is_empty(hash))
  code = Text.choose(U32, session_changed, 4401, Text.choose(U32, ok, 1, Text.choose(U32, U32.is_ge(status, 500), 1011, 4404)))
  exchange(socket, code, hash, body, "", "")

def request_headers(fields: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match fields:
    case Nil{}: []
    case Text.Field{+key, value} <> rest:
      hop = String.eq(key, "connection") || String.eq(key, "upgrade") || String.eq(key, "accept") || String.starts_with(key, "sec-websocket-") || String.starts_with(key, "hx-")
      +tail = request_headers(rest)
      Text.choose(List<&2, Text.Field>, hop, tail, Text.Field{key, value} <> tail)

def original_fields(request: Http.Request) -> List<&2, Text.Field>:
  Http.Request{_, _, _, fields, _} = request
  Text.Field{"accept", "text/html"} <> request_headers(fields)

def render_target(+fields: List<&2, Text.Field>, mode: String, url: String, decoded: Result<&2, &2, String, String>) -> Result<&2, &2, String, Http.Request>:
  match decoded:
    case Fail{error}: Fail{error}
    case Done{+target}:
      headers = Text.choose(List<&2, Text.Field>, String.eq(mode, "page"), fields,
        Text.Field{"hx-request", "true"} <> Text.Field{"hx-target", target} <> fields)
      Text.choose(Result<&2, &2, String, Http.Request>, Http.safe_value(target), Http.request_target("GET", Text.split_first(url, '?'), headers, ""), Fail{"Invalid target"})

def subscription(fields: List<&2, Text.Field>, parts: List<&2, String>) -> Result<&2, &2, String, Http.Request>:
  match parts:
    case [mode, encoded, url]: render_target(fields, mode, url, Text.decode(encoded, False{}))
    case _: Fail{"Invalid subscription"}

def render(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, parsed: Result<&2, &2, String, Http.Request>) -> IO(Socket & String):
  match parsed:
    case Fail{_}: exchange(socket, 4404, "", "", "", "")
    case Done{request}:
      do IO<Socket & String>:
        response : Http.Response <- handler(context, request)
        deliver(socket, response)

@unsafe def render_loop(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), +context: C, +fields: List<&2, Text.Field>, state: Socket & String) -> IO(Unit):
  match state:
    case (socket, ""): Socket.close(socket)
    case (socket, job):
      do IO<Unit>:
        next : Socket & String <- render(~C, ~handler, context, socket, subscription(fields, String.split(job, '\n')))
        render_loop(~C, ~handler, context, fields, next)

def start(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request, valid: Bool) -> IO(Unit):
  match valid:
    case False{}: end(socket, 403)
    case True{}:
      do IO<Unit>:
        result : Socket & String <- exchange(socket, 0, header(request, "sec-websocket-key"), "bwf2", database, header(request, "origin") ++ "\n" ++ header(request, "host"))
        render_loop(~C, ~handler, context, original_fields(request), result)

def serve(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request) -> IO(Unit):
  valid = String.eq(Http.request_path(request), "/_bwf/live") && String.eq(header(request, "sec-websocket-protocol"), "bwf2") &&
    String.eq(Http.request_method(request), "GET") && String.eq(header(request, "sec-websocket-version"), "13") &&
    List.any(~&2, ~String, ~upgrade_token, String.split(header(request, "connection"), ','))
  start(~C, ~handler, context, database, socket, request, valid)
