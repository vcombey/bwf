import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text

# One WebSocket is one render activation. Its original route, query and credentials
# remain in Bend; the native effect only owns framing, change notifications and digests.
def exchange(socket: Socket, operation: U32, a: String, b: String, c: String, d: String) -> IO(Socket & U32):
  import "./effs/exchange.c"
  import "./effs/exchange.js"

def header(request: Http.Request, name: String) -> String:
  Text.value_or(Http.header(request, name), "")

def upgrade_token(s: String) -> Bool:
  String.eq(String.to_lower(String.trim(s)), "upgrade")

def closed(result: Socket & U32) -> IO(Unit):
  (socket, _) = result
  Socket.close(socket)

def end(socket: Socket, code: U32) -> IO(Unit):
  do IO<Unit>:
    result : Socket & U32 <- exchange(socket, code, "", "", "", "")
    closed(result)

def deliver(socket: Socket, response: Http.Response, baseline: String) -> IO(Socket & U32):
  Http.Response{+status, +fields, body} = response
  +hash = Text.value_or(Text.lookup(fields, "X-Bwf-Snapshot"), "")
  session_changed = Bool.not(Maybe.is_none(&2, String, Text.lookup(fields, "Set-Cookie"))) ||
    U32.is_eq(status, 401) || U32.is_eq(status, 403) || U32.is_eq(status, 303) ||
    Bool.not(Maybe.is_none(&2, String, Text.lookup(fields, "HX-Redirect")))
  ok = U32.is_eq(status, 200) && Bool.not(String.is_empty(hash))
  code = Text.choose(U32, session_changed, 4401, Text.choose(U32, ok, 1, Text.choose(U32, U32.is_ge(status, 500), 1011, 4404)))
  exchange(socket, code, hash, body, baseline, "")

@unsafe def render_loop(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), +context: C, +request: Http.Request, state: Socket & U32, baseline: String) -> IO(Unit):
  match state:
    case (socket, 0): Socket.close(socket)
    case (socket, _):
      do IO<Unit>:
        response : Http.Response <- handler(context, request)
        result : Socket & U32 <- deliver(socket, response, baseline)
        render_loop(~C, ~handler, context, request, result, "")

def forbidden(socket: Socket) -> IO(Unit):
  end(socket, 403)

def request_headers(fields: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match fields:
    case Nil{}: []
    case Text.Field{+key, value} <> rest:
      hop = String.eq(key, "connection") || String.eq(key, "upgrade") || String.starts_with(key, "sec-websocket-") || String.starts_with(key, "hx-")
      +tail = request_headers(rest)
      Text.choose(List<&2, Text.Field>, hop, tail, Text.Field{key, value} <> tail)

def render_request(request: Http.Request, mode: String, target: String) -> Http.Request:
  Http.Request{_, path, query, fields, _} = request
  +clean = request_headers(fields)
  headers = Text.choose(List<&2, Text.Field>, String.eq(mode, "page"), clean,
    Text.Field{"hx-request", "true"} <> Text.Field{"hx-target", target} <> clean)
  Http.Request{"GET", path, query, headers, ""}

def start(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request, mode: String, target: String, baseline: String, valid: Bool) -> IO(Unit):
  match valid:
    case False{}: forbidden(socket)
    case True{}:
      do IO<Unit>:
        result : Socket & U32 <- exchange(socket, 0, header(request, "sec-websocket-key"), header(request, "sec-websocket-protocol"), database, header(request, "origin") ++ "\n" ++ header(request, "host"))
        render_loop(~C, ~handler, context, render_request(request, mode, target), result, baseline)

def decoded(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request, +mode: String, baseline: String, target: Result<&2, &2, String, String>) -> IO(Unit):
  match target:
    case Fail{_}: forbidden(socket)
    case Done{+id}:
      scope = (String.eq(mode, "page") && String.is_empty(id)) || ((String.eq(mode, "inner") || String.eq(mode, "outer")) && Bool.not(String.is_empty(id)))
      valid = scope && Nat.is_le(String.length(id), 256n) && Http.safe_value(id) &&
        String.eq(Http.request_method(request), "GET") && String.eq(header(request, "sec-websocket-version"), "13") &&
        List.any(~&2, ~String, ~upgrade_token, String.split(header(request, "connection"), ','))
      start(~C, ~handler, context, database, socket, request, mode, id, baseline, valid)

def handshake(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, request: Http.Request, protocol: List<&2, String>) -> IO(Unit):
  match protocol:
    case ["bwf1", mode, baseline, target]: decoded(~C, ~handler, context, database, socket, request, mode, baseline, Text.decode(target, False{}))
    case _: forbidden(socket)

def serve(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request) -> IO(Unit):
  handshake(~C, ~handler, context, database, socket, request, String.split(header(request, "sec-websocket-protocol"), '.'))
