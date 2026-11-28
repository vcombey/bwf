import Base
import ./Http.bend as Http
import ./Text.bend as Text

def encode_path(path: String) -> String:
  match path:
    case SNil{}: ""
    case SCon{'/', rest}: "/" ++ encode_path(rest)
    case SCon{c, rest}: Text.encode_char(c) ++ encode_path(rest)

def asset_path(path: String) -> String:
  match path:
    case SCon{'/', rest}: "/static/" ++ encode_path(rest)
    case _: "/static/" ++ encode_path(path)

def matches(+path: String) -> Bool:
  String.eq(path, "/static") || String.starts_with(path, "/static/")

def send_asset(socket: Socket, path: String, method: String) -> IO(Socket):
  import "./effs/send_asset.c"
  import "./effs/send_asset.js"

def decoded_path(decoded: Result<&2, &2, String, String>) -> String:
  match decoded:
    case Done{path}: path
    case Fail{_}: ""

def serve(socket: Socket, request: Http.Request) -> IO(Unit):
  Http.Request{method, path, _, _, _} = request
  do IO<Unit>:
    sent : Socket <- send_asset(socket, decoded_path(Text.decode(path, False{})), method)
    Socket.close(sent)
