import Base
import ../libs/http/Http.bend as Http
import ../libs/http/Text.bend as Text
import ../src/Bwf/Server.bend as Server

def app(request: Http.Request) -> IO(Http.Response):
  match request:
    case Http.Request{method, "/echo", query, headers, body}:
      do IO<Http.Response>:
        q : String = Text.value_or(Text.lookup(query, "q"), "")
        value : String = Text.value_or(Text.lookup(headers, "x-test"), "")
        return Http.text(201, method ++ "|" ++ q ++ "|" ++ value ++ "|" ++ body)
    case _:
      do IO<Http.Response>:
        return Http.text(200, "Bonjour é😀")

def main() -> IO(Unit):
  Server.serve(~app, "127.0.0.1", 18087)
