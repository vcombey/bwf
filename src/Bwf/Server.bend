import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Transport.bend as Transport

def send_result(result: Socket & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (socket, status) = result
  Socket.close(socket)

def send(socket: Socket, head: Bool, response: Http.Response) -> IO(Unit):
  do IO<Unit>:
    sent : Socket & Result<&1, &1, U32 & String, Unit> <- TCP.send(socket, Http.render(response, head))
    send_result(sent)

def parsed(~handler: Http.Request -> IO(Http.Response), socket: Socket, result: Result<&2, &2, String, Http.Request>) -> IO(Unit):
  match result:
    case Fail{message}: send(socket, False{}, Http.text(400, message))
    case Done{+request}:
      do IO<Unit>:
        response : Http.Response <- handler(request)
        send(socket, String.eq(Http.request_method(request), "HEAD"), response)

def received(~handler: Http.Request -> IO(Http.Response), result: Socket & Result<&1, &1, U32 & String, String>) -> IO(Unit):
  (socket, raw) = result
  match raw:
    case Fail{(code, message)}: send(socket, False{}, Http.text(code, message))
    case Done{text}: parsed(~handler, socket, Http.parse(text))

def connection(~handler: Http.Request -> IO(Http.Response), socket: Socket) -> IO(Unit):
  do IO<Unit>:
    result : Socket & Result<&1, &1, U32 & String, String> <- Transport.receive(socket, 1048576, 10000)
    received(~handler, result)

def accepted(~handler: Http.Request -> IO(Http.Response), socket: Result<&1, &1, U32 & String, Socket>) -> IO(Unit):
  match socket:
    case Fail{(code, message)}: IO.print_err("Accept failed")
    case Done{value}: IO.spawn(Unit, connection(~handler, value))

def accept_step(~handler: Http.Request -> IO(Http.Response), pair: Listener & Result<&1, &1, U32 & String, Socket>) -> IO(Listener):
  (listener, socket) = pair
  do IO<Listener>:
    accepted(~handler, socket)
    return listener

# The accept loop is the only unbounded recursion; request code stays total.
@unsafe def accept_loop(~handler: Http.Request -> IO(Http.Response), listener: Listener) -> IO(Unit):
  do IO<Unit>:
    pair : Listener & Result<&1, &1, U32 & String, Socket> <- TCP.accept(listener)
    next : Listener <- accept_step(~handler, pair)
    accept_loop(~handler, next)

def serve(~handler: Http.Request -> IO(Http.Response), host: String, port: U32) -> IO(Unit):
  do IO<Unit>:
    listener : Listener <- IO.try(Listener, Transport.listen(host, port))
    IO.print("Bwf listening")
    accept_loop(~handler, listener)
