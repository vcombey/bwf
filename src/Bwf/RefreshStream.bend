import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ./Cookie.bend as Cookie
import ./Session.bend as Session
import ./LiveView.bend as Live

# The native scheduler selects one dirty subscription at a time on this socket.
# An empty descriptor signals disconnect. Each action uses the authenticated HTTP headers.
def exchange(socket: Socket, operation: U32, a: String, b: String, c: String, d: String) -> IO(Socket & String):
  import "./effs/exchange.c"
  import "./effs/exchange.js"

def header(request: Http.Request, name: String) -> String:
  Text.value_or(Http.header(request, name), "")

def query_fields(fields: List<&2, Text.Field>) -> List<&2, String>:
  match fields:
    case Nil{}: []
    case Text.Field{key, value} <> rest: (Text.encode(key) ++ "=" ++ Text.encode(value)) <> query_fields(rest)

def replay_header(field: Text.Field) -> Bool:
  Text.Field{name, _} = field
  Bool.not(String.eq(String.to_lower(name), "cookie"))

def stored_request(+request: Http.Request) -> String:
  +query = String.join(query_fields(Http.request_query(request)), "&")
  fields = List.filter(~Text.Field, ~replay_header, Http.request_headers(request))
  "GET " ++ Http.request_path(request) ++ Text.choose(String, String.is_empty(query), "", "?" ++ query) ++
    " HTTP/1.1\r\n" ++ Http.render_headers(fields) ++ "\r\n"

def begin_http(socket: Socket, database: String) -> IO(Socket & String):
  exchange(socket, 3, database, "", "", "")

def saved(result: Socket & String, response: Http.Response) -> Socket & Http.Response:
  (next, _) = result
  (next, response)

def save_http(socket: Socket, owner: String, hash: String, request: String, response: Http.Response) -> IO(Socket & Http.Response):
  do IO<Socket & Http.Response>:
    result : Socket & String <- exchange(socket, 4, owner, hash, request, "")
    return saved(result, response)

def token_from_pair(pair: String & String) -> String:
  (_, token) = pair
  token

def token_from_cookie(parts: String & String) -> String:
  (pair, _) = parts
  token_from_pair(Text.split_first(pair, '='))

def issued_session(fields: List<&2, Text.Field>, fallback: String) -> String:
  match fields:
    case Nil{}: fallback
    case +field <> rest:
      Text.Field{_, value} = field
      token = token_from_cookie(Text.split_first(value, ';'))
      Text.choose(String, Session.is_session_cookie(field), token, issued_session(rest, fallback))

def owner(session: String, anonymous: String) -> IO(String):
  Live.digest(Json.quote(session) ++ Json.quote(anonymous))

def register(socket: Socket, +request: Http.Request, +response: Http.Response, hash: String, session: String, anonymous: String) -> IO(Socket & Http.Response):
  match session anonymous:
    case "" "":
      do IO<Socket & Http.Response>:
        +token : String <- Session.random_token(8n)
        key : String <- owner("", token)
        origin : Result<&1, &1, U32 & String, String> <- IO.get_env("BWF_PUBLIC_ORIGIN")
        secure : Bool = String.starts_with(Result.default(&1, &1, U32 & String, String, origin, ""), "https://")
        save_http(socket, key, hash, stored_request(request), Cookie.set("bwf_live", token, secure, 86400, response))
    case +signed anon:
      do IO<Socket & Http.Response>:
        key : String <- owner(signed, Text.choose(String, String.is_empty(signed), anon, ""))
        save_http(socket, key, hash, stored_request(request), response)

def finish_capture(live: Bool, socket: Socket, +request: Http.Request, response: Http.Response, fields: List<&2, Text.Field>, hash: String) -> IO(Socket & Http.Response):
  match live:
    case True{}: register(socket, request, response, hash, issued_session(fields, Text.value_or(Cookie.get(request, "bwf_session"), "")),
      Text.value_or(Cookie.get(request, "bwf_live"), ""))
    case False{}: save_http(socket, "", "", "", response)

def finish_http(socket: Socket, request: Http.Request, +response: Http.Response) -> IO(Socket & Http.Response):
  Http.Response{status, +fields, _} = response
  +hash = Text.value_or(Text.lookup(fields, "X-Bwf-Snapshot"), "")
  finish_capture(U32.is_eq(status, 200) && Bool.not(String.is_empty(hash)), socket, request, response, fields, hash)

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
    Bool.not(Maybe.is_none(&2, String, Text.lookup(fields, "HX-Location")))
  ok = U32.is_eq(status, 200) && Bool.not(String.is_empty(hash))
  skip = U32.is_eq(status, 204) && String.eq(Text.value_or(Text.lookup(fields, "X-Bwf-Refresh"), ""), "skip")
  code = Text.choose(U32, session_changed, 4401, Text.choose(U32, skip, 2, Text.choose(U32, ok, 1, Text.choose(U32, U32.is_ge(status, 500), 1011, 4404))))
  exchange(socket, code, hash, body, "", "")

def replay(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, cookie: String, parsed: Result<&2, &2, String, Http.Request>) -> IO(Socket & String):
  match parsed:
    case Fail{_}: exchange(socket, 4404, "", "", "", "")
    case Done{Http.Request{method, path, query, fields, body}}:
      do IO<Socket & String>:
        response : Http.Response <- handler(context, Http.Request{method, path, query, Text.Field{"cookie", cookie} <> fields, body})
        deliver(socket, response)

@unsafe def render_loop(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), +context: C, +cookie: String, state: Socket & String) -> IO(Unit):
  match state:
    case (socket, ""): Socket.close(socket)
    case (socket, "expired"):
      do IO<Unit>:
        next : Socket & String <- exchange(socket, 4410, "", "", "", "")
        render_loop(~C, ~handler, context, cookie, next)
    case (socket, job):
      do IO<Unit>:
        next : Socket & String <- replay(~C, ~handler, context, socket, cookie, Http.parse(job))
        render_loop(~C, ~handler, context, cookie, next)

def start(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request, valid: Bool) -> IO(Unit):
  match valid:
    case False{}: end(socket, 403)
    case True{}:
      do IO<Unit>:
        +session : String = Text.value_or(Cookie.get(request, "bwf_session"), "")
        key : String <- owner(session, Text.choose(String, String.is_empty(session), Text.value_or(Cookie.get(request, "bwf_live"), ""), ""))
        result : Socket & String <- exchange(socket, 0, header(request, "sec-websocket-key"), "bwf3", database,
          header(request, "origin") ++ "\n" ++ header(request, "host") ++ "\n" ++ key)
        render_loop(~C, ~handler, context, header(request, "cookie"), result)

def serve(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, database: String, socket: Socket, +request: Http.Request) -> IO(Unit):
  valid = String.eq(Http.request_path(request), "/_bwf/live") && String.eq(header(request, "sec-websocket-protocol"), "bwf3") &&
    String.eq(Http.request_method(request), "GET") && String.eq(header(request, "sec-websocket-version"), "13") &&
    List.any(~&2, ~String, ~upgrade_token, String.split(header(request, "connection"), ','))
  start(~C, ~handler, context, database, socket, request, valid)
