import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text

def close_written(result: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (handle, written) = result
  do IO<Unit>:
    File.close(handle)
    IO.pass(Unit, written)

def write(path: String, contents: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, contents)
    close_written(result)

def content_type(headers: List<&2, Text.Field>) -> String:
  match headers:
    case Nil{}: ""
    case Text.Field{name, value} <> rest:
      Text.choose(String, String.eq(String.to_lower(name), "content-type"), String.to_lower(String.trim(value)), content_type(rest))

def save_response(+path: String, file: String, response: Http.Response) -> IO(Unit):
  Http.Response{+status, headers, body} = response
  +mime = content_type(headers)
  Text.choose(IO(Unit), U32.is_eq(status, 200) && (String.eq(mime, "text/html") || String.starts_with(mime, "text/html;")),
    write(file, body),
    IO.die(Unit, 1, "Cannot export " ++ path ++ ": expected HTTP 200 text/html, got " ++ U32.show(status) ++ " " ++ mime))

def request_result(path: String, result: Result<&2, &2, String, Http.Request>) -> IO(Http.Request):
  match result:
    case Done{value}: do IO<Http.Request>: return value
    case Fail{message}: IO.die(Http.Request, 1, "Cannot export " ++ path ++ ": " ++ message)

def request(+path: String) -> IO(Http.Request):
  request_result(path, Http.request_target("GET", (path, ""), [Text.Field{"accept", "text/html"}], ""))

def render(~handler: Http.Request -> IO(Http.Response), +directory: String, paths: List<&2, String>, +index: Nat) -> IO(Unit):
  match paths:
    case Nil{}: do IO<Unit>: return Unit{}
    case +path <> rest:
      do IO<Unit>:
        input : Http.Request <- request(path)
        response : Http.Response <- handler(input)
        save_response(path, directory ++ "/" ++ Nat.show(index) ++ ".html", response)
        render(~handler, directory, rest, Nat.add(index, 1n))

def write_pages(~handler: Http.Request -> IO(Http.Response), +paths: List<&2, String>, result: Result<&1, &1, U32 & String, String>) -> IO(Unit):
  match result:
    case Fail{_}: IO.die(Unit, 1, "Run this entry point with bwf static")
    case Done{+directory}:
      do IO<Unit>:
        render(~handler, directory, paths, 0n)
        write(directory ++ "/routes", String.join(paths, "\n") ++ "\n")

# Call this from a static entry point with the public paths to render at build time.
def export(~handler: Http.Request -> IO(Http.Response), paths: List<&2, String>) -> IO(Unit):
  do IO<Unit>:
    result : Result<&1, &1, U32 & String, String> <- IO.get_env("BWF_STATIC_DIR")
    write_pages(~handler, paths, result)
