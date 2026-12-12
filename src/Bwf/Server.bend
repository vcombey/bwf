import Base
import ../../libs/sql/Sql.bend as Sql
import ./ServerLog.bend as Log
import ./RefreshStream.bend as Stream
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/http/Transport.bend as Transport
import ../../libs/http/Static.bend as Static

# Only a successfully written response can hand the socket back to the reader.
type Next is Type:
  CloseSocket{}
  Reuse{run: Socket -> IO(Unit)}

def finish(socket: Socket, next: Next) -> IO(Unit):
  match next:
    case CloseSocket{}: Socket.close(socket)
    case Reuse{run}: run(socket)

def send_result(status: U32, next: Next, result: Socket & Result<&1, &1, Transport.SendFailure(), Unit>) -> IO(Unit):
  match result:
    case (socket, Done{_}):
      do IO<Unit>:
        Log.completed(status)
        finish(socket, next)
    case (socket, Fail{_}):
      do IO<Unit>:
        Log.interrupted()
        Socket.close(socket)

def write_response(socket: Socket, head: Bool, +response: Http.Response, keep: Bool, next: Next) -> IO(Unit):
  Http.Response{status, _, _} = response
  do IO<Unit>:
    sent : Socket & Result<&1, &1, Transport.SendFailure(), Unit> <- TCP.send(socket, Http.render_connection(response, head, keep))
    send_result(status, next, sent)

def send(socket: Socket, head: Bool, +response: Http.Response, next: Next) -> IO(Unit):
  Http.Response{status, fields, _} = response
  match next:
    case CloseSocket{}: write_response(socket, head, response, False{}, CloseSocket{})
    case Reuse{run}:
      +keep = U32.is_ge(status, 200) && Bool.not(Http.wants_close(fields))
      write_response(socket, head, response, keep, Text.choose(Next, keep, Reuse{run}, CloseSocket{}))

def respond(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, +request: Http.Request, static: Bool, next: Next) -> IO(Unit):
  match static:
    case True{}: Static.serve(socket, request)
    case False{}:
      do IO<Unit>:
        Log.begin(Http.request_method(request))
        response : Http.Response <- handler(context, request)
        send(socket, String.eq(Http.request_method(request), "HEAD"), response, next)

def http_request(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, +request: Http.Request, next: Next) -> IO(Unit):
  respond(~C, ~handler, context, socket, request, Static.matches(Http.request_path(request)), next)

def send_capture(result: Socket & Http.Response, next: Next) -> IO(Unit):
  (socket, response) = result
  send(socket, False{}, response, next)

def capture_response(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, +request: Http.Request, opened: Socket & String, next: Next) -> IO(Unit):
  (socket, _) = opened
  do IO<Unit>:
    Log.begin(Http.request_method(request))
    response : Http.Response <- handler(context, request)
    result : Socket & Http.Response <- Stream.finish_http(socket, request, response)
    send_capture(result, next)

def capture_get(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), database: String, context: C, socket: Socket, request: Http.Request, next: Next) -> IO(Unit):
  do IO<Unit>:
    opened : Socket & String <- Stream.begin_http(socket, database)
    capture_response(~C, ~handler, context, request, opened, next)

def live_get(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), database: String, context: C, socket: Socket, request: Http.Request, capture: Bool, next: Next) -> IO(Unit):
  match capture:
    case True{}: capture_get(~C, ~handler, database, context, socket, request, next)
    case False{}: http_request(~C, ~handler, context, socket, request, next)

def live_http(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), database: String, context: C, socket: Socket, +request: Http.Request, next: Next) -> IO(Unit):
  capture = String.eq(Http.request_method(request), "GET") && Bool.not(Static.matches(Http.request_path(request)))
  live_get(~C, ~handler, database, context, socket, request, capture, next)

def refresh_or_http(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), ~database: C -> String, stream: Bool, +context: C, socket: Socket, request: Http.Request, next: Next) -> IO(Unit):
  match stream:
    case True{}: Stream.serve(~C, ~handler, context, database(context), socket, request)
    case False{}: live_http(~C, ~handler, database(context), context, socket, request, next)

def refresh_request(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), ~database: C -> String, context: C, socket: Socket, +request: Http.Request, next: Next) -> IO(Unit):
  stream = String.eq(String.to_lower(Stream.header(request, "upgrade")), "websocket")
  refresh_or_http(~C, ~handler, ~database, stream, context, socket, request, next)

def reject(socket: Socket, code: U32, message: String) -> IO(Unit):
  do IO<Unit>:
    Log.begin("")
    send(socket, False{}, Http.text(code, message), CloseSocket{})

def parsed(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), context: C, socket: Socket, result: Result<&2, &2, String, Http.Request>, next: Next) -> IO(Unit):
  match result:
    case Fail{message}: reject(socket, 400, message)
    case Done{+request}:
      handle(context, socket, request, Text.choose(Next, Http.wants_close(Http.request_headers(request)), CloseSocket{}, next))

def request_fields(xs: List<&1, String & String>) -> List<&2, Text.Field>:
  match xs:
    case Nil{}: []
    case (k,v) <> rest: Text.Field{k,v} <> request_fields(rest)

def received(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), context: C, result: Socket & Result<&1, &1, U32 & String, Transport.Parts>, next: Next) -> IO(Unit):
  (socket, raw) = result
  match raw:
    case Fail{(code, message)}: reject(socket, code, message)
    case Done{("", _)}: Socket.close(socket)
    case Done{(method, (target, (fields, body)))}:
      request = Http.request_target(method, Text.split_first(target, '?'), request_fields(fields), body)
      parsed(~C, ~handle, context, socket, request, next)

def read_request(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), context: C, socket: Socket, next: Next) -> IO(Unit):
  do IO<Unit>:
    result : Socket & Result<&1, &1, U32 & String, Transport.Parts> <- Transport.receive(socket, 1048576, 10000)
    received(~C, ~handle, context, result, next)

def connection(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), +context: C, remaining: Nat, socket: Socket) -> IO(Unit):
  match remaining:
    case 0n: read_request(~C, ~handle, context, socket, CloseSocket{})
    case 1n+n: read_request(~C, ~handle, context, socket, Reuse{s => connection(~C, ~handle, context, n, s)})

def accepted(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), context: C, socket: Result<&1, &1, U32 & String, Socket>) -> IO(Unit):
  match socket:
    case Fail{(code, message)}: Log.failure("http.accept_failed")
    case Done{value}: IO.spawn(Unit, connection(~C, ~handle, context, 255n, value))

def accept_step(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), context: C, pair: Listener & Result<&1, &1, U32 & String, Socket>) -> IO(Listener):
  (listener, socket) = pair
  do IO<Listener>:
    accepted(~C, ~handle, context, socket)
    return listener

# The accept loop is the only unbounded recursion; request code stays total.
@unsafe def accept_loop(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), +context: C, listener: Listener) -> IO(Unit):
  do IO<Unit>:
    pair : Listener & Result<&1, &1, U32 & String, Socket> <- TCP.accept(listener)
    next : Listener <- accept_step(~C, ~handle, context, pair)
    accept_loop(~C, ~handle, context, next)

def bound(result: Result<&1, &1, U32 & String, Listener>) -> IO(Listener):
  match result:
    case Done{listener}: IO.pure(Listener, listener)
    case Fail{(code, message)}:
      do IO<Listener>:
        Log.failure("http.listen_failed")
        IO.die(Listener, code, message)

def serve_requests(~C: Data, ~handle: C -> Socket -> Http.Request -> Next -> IO(Unit), context: C, host: String, +port: U32) -> IO(Unit):
  do IO<Unit>:
    result : Result<&1, &1, U32 & String, Listener> <- Transport.listen(host, port)
    listener : Listener <- bound(result)
    Log.listening(port)
    accept_loop(~C, ~handle, context, listener)

def serve_with(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, host: String, port: U32) -> IO(Unit):
  serve_requests(~C, ~(ctx => socket => req => next => http_request(~C, ~handler, ctx, socket, req, next)), context, host, port)

def pool_result(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Done{_}: IO.pure(Unit, Unit{})
    case Fail{message}:
      do IO<Unit>:
        Log.database_failure(message, "db.pool_failed")
        IO.die(Unit, 1, "Database pool failed")

def serve_with_refresh(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), ~database: C -> String, +context: C, host: String, port: U32) -> IO(Unit):
  do IO<Unit>:
    result : Sql.Outcome(Unit) <- Sql.with_application_pool(Unit, database(context), 20, _ =>
      do IO<Sql.Outcome(Unit)>:
        serve_requests(~C, ~(ctx => socket => req => next => refresh_request(~C, ~handler, ~database, ctx, socket, req, next)), context, host, port)
        return Done{Unit{}})
    pool_result(result)

def serve(~handler: Http.Request -> IO(Http.Response), host: String, port: U32) -> IO(Unit):
  serve_with(~Unit, ~(unit => request => handler(request)), Unit{}, host, port)
