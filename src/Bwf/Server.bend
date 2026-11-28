import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Transport.bend as Transport
import ../../libs/http/Static.bend as Static

def send_result(result: Socket & Result<&1, &1, Transport.SendFailure(), Unit>) -> IO(Unit):
  (socket, status) = result
  Socket.close(socket)

def send(socket: Socket, head: Bool, response: Http.Response) -> IO(Unit):
  do IO<Unit>:
    sent : Socket & Result<&1, &1, Transport.SendFailure(), Unit> <- TCP.send(socket, Http.render(response, head))
    send_result(sent)

def respond(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, +request: Http.Request, static: Bool) -> IO(Unit):
  match static:
    case True{}: Static.serve(socket, request)
    case False{}:
      do IO<Unit>:
        response : Http.Response <- handler(context, request)
        send(socket, String.eq(Http.request_method(request), "HEAD"), response)

def parsed(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket, result: Result<&2, &2, String, Http.Request>) -> IO(Unit):
  match result:
    case Fail{message}: send(socket, False{}, Http.text(400, message))
    case Done{+request}:
      respond(~C, ~handler, context, socket, request, Static.matches(Http.request_path(request)))

def received(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, result: Socket & Result<&1, &1, U32 & String, String>) -> IO(Unit):
  (socket, raw) = result
  match raw:
    case Fail{(code, message)}: send(socket, False{}, Http.text(code, message))
    case Done{text}: parsed(~C, ~handler, context, socket, Http.parse(text))

def connection(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Socket) -> IO(Unit):
  do IO<Unit>:
    result : Socket & Result<&1, &1, U32 & String, String> <- Transport.receive(socket, 1048576, 10000)
    received(~C, ~handler, context, result)

def accepted(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, socket: Result<&1, &1, U32 & String, Socket>) -> IO(Unit):
  match socket:
    case Fail{(code, message)}: IO.print_err("Accept failed")
    case Done{value}: IO.spawn(Unit, connection(~C, ~handler, context, value))

def accept_step(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, pair: Listener & Result<&1, &1, U32 & String, Socket>) -> IO(Listener):
  (listener, socket) = pair
  do IO<Listener>:
    accepted(~C, ~handler, context, socket)
    return listener

# The accept loop is the only unbounded recursion; request code stays total.
@unsafe def accept_loop(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), +context: C, listener: Listener) -> IO(Unit):
  do IO<Unit>:
    pair : Listener & Result<&1, &1, U32 & String, Socket> <- TCP.accept(listener)
    next : Listener <- accept_step(~C, ~handler, context, pair)
    accept_loop(~C, ~handler, context, next)

def serve_with(~C: Data, ~handler: C -> Http.Request -> IO(Http.Response), context: C, host: String, port: U32) -> IO(Unit):
  do IO<Unit>:
    listener : Listener <- IO.try(Listener, Transport.listen(host, port))
    IO.print("Bwf listening")
    accept_loop(~C, ~handler, context, listener)

def serve(~handler: Http.Request -> IO(Http.Response), host: String, port: U32) -> IO(Unit):
  serve_with(~Unit, ~(unit => request => handler(request)), Unit{}, host, port)
