import Base
import ../libs/http/Http.bend as Http
import ../src/Bwf/Server.bend as Server

def app(request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    return Http.text(200, "Bonjour é😀")

def main() -> IO(Unit):
  Server.serve(~app, "127.0.0.1", 18087)
