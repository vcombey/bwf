import Base
import ../../libs/sql/Sql.bend as Sql
import ./ServerLog.bend as Log
import ./RefreshStream.bend as Stream
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/http/Transport.bend as Transport
import ../../libs/http/Static.bend as Static

def outcome(status: U32, result: Result<&1, &1, Transport.SendFailure(), Unit>) -> IO(Unit):
  match result:
    case Done{_}: Log.completed(status)
    case Fail{_}: Log.interrupted()

def send_result(status: U32, result: Socket & Result<&1, &1, Transport.SendFailure(), Unit>) -> IO(Unit):
  (socket, sent) = result
  do IO<Unit>:
    outcome(status, sent)
    Socket.close(socket)

def send(socket: Socket, head: Bool, +response: Http.Response) -> IO(Unit):
  Http.Response{status, _, _} = response
  do IO<Unit>:
    sent : Socket & Result<&1, &1, Transport.SendFailure(), Unit> <- TCP.send(socket, Http.render(response, head))
    send_result(status, sent)

def respond(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, +request: Http.Request, static: Bool) -> IO(Unit):
  match static:
    case True{}: Static.serve(socket, request)
    case False{}:
      do IO<Unit>:
        Log.begin(Http.request_method(request))
        response : Http.Response <- handler(context, request)
        send(socket, String.eq(Http.request_method(request), "HEAD"), response)

def http_request(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, +request: Http.Request) -> IO(Unit):
  respond(~C, ~handler, context, socket, request, Static.matches(Http.request_path(request)))

def send_capture(result: Socket & Http.Response) -> IO(Unit):
  (socket, response) = result
  send(socket, False{}, response)

def capture_response(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, +request: Http.Request, opened: Socket & String) -> IO(Unit):
  (socket, _) = opened
  do IO<Unit>:
    Log.begin(Http.request_method(request))
    response : Http.Response <- handler(context, request)
    result : Socket & Http.Response <- Stream.finish_http(socket, request, response)
    send_capture(result)

def capture_get(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), database: String, context: C, socket: Socket, request: Http.Request) -> IO(Unit):
  do IO<Unit>:
    opened : Socket & String <- Stream.begin_http(socket, database)
    capture_response(~C, ~handler, context, request, opened)

def live_get(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), database: String, context: C, socket: Socket, request: Http.Request, capture: Bool) -> IO(Unit):
  match capture:
    case True{}: capture_get(~C, ~handler, database, context, socket, request)
    case False{}: http_request(~C, ~handler, context, socket, request)

def live_http(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), database: String, context: C, socket: Socket, +request: Http.Request) -> IO(Unit):
  capture = String.eq(Http.request_method(request), "GET") && Bool.not(Static.matches(Http.request_path(request)))
  live_get(~C, ~handler, database, context, socket, request, capture)

def refresh_or_http(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), ~database: C -> String, stream: Bool, +context: C, socket: Socket, request: Http.Request) -> IO(Unit):
  match stream:
    case True{}: Stream.serve(~C, ~handler, context, database(context), socket, request)
    case False{}: live_http(~C, ~handler, database(context), context, socket, request)

def refresh_request(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), ~database: C -> String, context: C, socket: Socket, +request: Http.Request) -> IO(Unit):
  stream = String.eq(String.to_lower(Stream.header(request, "upgrade")), "websocket")
  refresh_or_http(~C, ~handler, ~database, stream, context, socket, request)

def reject(socket: Socket, code: U32, message: String) -> IO(Unit):
  do IO<Unit>:
    Log.begin("")
    send(socket, False{}, Http.text(code, message))

def parsed(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), context: C, socket: Socket, result: Result<&2, &2, String, Http.Request>) -> IO(Unit):
  match result:
    case Fail{message}: reject(socket, 400, message)
    case Done{request}: handle(context, socket, request)

def received(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), context: C, result: Socket & Result<&1, &1, U32 & String, String>) -> IO(Unit):
  (socket, raw) = result
  match raw:
    case Fail{(code, message)}: reject(socket, code, message)
    case Done{text}: parsed(~C, ~handle, context, socket, Http.parse(text))

def connection(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), context: C, socket: Socket) -> IO(Unit):
  do IO<Unit>:
    result : Socket & Result<&1, &1, U32 & String, String> <- Transport.receive(socket, 1048576, 10000)
    received(~C, ~handle, context, result)

def accepted(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), context: C, socket: Result<&1, &1, U32 & String, Socket>) -> IO(Unit):
  match socket:
    case Fail{(code, message)}: Log.failure("http.accept_failed")
    case Done{value}: IO.spawn(Unit, connection(~C, ~handle, context, value))

def accept_step(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), context: C, pair: Listener & Result<&1, &1, U32 & String, Socket>) -> IO(Listener):
  (listener, socket) = pair
  do IO<Listener>:
    accepted(~C, ~handle, context, socket)
    return listener

# The accept loop is the only unbounded recursion; request code stays total.
@unsafe def accept_loop(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), +context: C, listener: Listener) -> IO(Unit):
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

def serve_requests(~C: Data, ~handle: C -> Socket -> Http.Request -> IO(Unit), context: C, host: String, +port: U32) -> IO(Unit):
  do IO<Unit>:
    result : Result<&1, &1, U32 & String, Listener> <- Transport.listen(host, port)
    listener : Listener <- bound(result)
    Log.listening(port)
    accept_loop(~C, ~handle, context, listener)

def serve_with(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, host: String, port: U32) -> IO(Unit):
  serve_requests(~C, ~(ctx => socket => req => http_request(~C, ~handler, ctx, socket, req)), context, host, port)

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
        serve_requests(~C, ~(ctx => socket => req => refresh_request(~C, ~handler, ~database, ctx, socket, req)), context, host, port)
        return Done{Unit{}})
    pool_result(result)

def serve(~handler: Http.Request -> IO(Http.Response), host: String, port: U32) -> IO(Unit):
  serve_with(~Unit, ~(unit => request => handler(request)), Unit{}, host, port)
