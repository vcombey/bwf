import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

# Each browser has its own cookie and CSRF state in the test's private directory.
type Client is Data:
  Client{base: String, state: String}

type Reply is Data:
  Reply{headers: String, body: String}

def first(parts: String & String) -> String:
  (a, _) = parts
  a

def header_line(parts: String & String, name: String) -> String:
  (key, value) = parts
  Text.choose(String, String.eq(String.to_lower(key), name), String.trim(value), "")

def header_lines(lines: List<&2, String>, +name: String) -> String:
  match lines:
    case Nil{}: ""
    case h <> rest:
      +found = header_line(Text.split_first(h, ':'), name)
      Lex.select(String, String.is_empty(found), _ => header_lines(rest, name), _ => found)

def header(r: Reply, name: String) -> String:
  Reply{headers, _} = r
  header_lines(String.lines(headers), name)

def body(r: Reply) -> String:
  Reply{_, text} = r
  text

def hits(text: String, +prefix: String, +size: Nat) -> List<&2, String>:
  match text:
    case SNil{}: []
    case SCon{+c, +tail}:
      +all : String = SCon{c, tail}
      Lex.select(List<&2, String>, String.starts_with(all, prefix),
        _ => first(Text.split_first(String.drop(all, size), '"')) <> hits(tail, prefix, size),
        _ => hits(tail, prefix, size))

def values(text: String, +prefix: String) -> List<&2, String>:
  hits(text, prefix, String.length(prefix))

def token_field() -> String:
  "name=\"_csrf\" value=\""

def folder(client: Client) -> String:
  Client{_, path} = client
  path

def saved(client: Client, field: String) -> IO(String):
  Host.read(folder(client) ++ "." ++ field)

def initialize(+client: Client) -> IO(Unit):
  +path = folder(client)
  do IO<Unit>:
    Host.write(path ++ ".cookie", "")
    Host.write(path ++ ".csrf", "")

def remember(path: String, value: String) -> IO(Unit):
  match value:
    case SNil{}:
      do IO<Unit>:
        return Unit{}
    case _: Host.write(path, value)

def form_args(fields: List<&2, String>) -> List<String>:
  match fields:
    case Nil{}: []
    case field <> rest: "--data-urlencode" <> field <> form_args(rest)

def header_args(fields: List<&2, String>) -> List<String>:
  match fields:
    case Nil{}: []
    case field <> rest: "--header" <> field <> header_args(rest)

def request_with_headers(+client: Client, +method: String, +path: String, fields: List<&2, String>, request_headers: List<&2, String>, +status: String) -> IO(Reply):
  Client{base, +state} = client
  +headers = state ++ ".headers"
  +file = state ++ ".body"
  +head = String.eq(method, "HEAD")
  do IO<Reply>:
    cookie : String <- saved(client, "cookie")
    +actual : String <- Host.run("curl", "--disable" <> "--silent" <> "--show-error" <> "--noproxy" <> "*" <> "--max-time" <> "20" <>
      "--dump-header" <> headers <> "--output" <> Text.choose(String, head, "/dev/null", file) <> "--write-out" <> "%{http_code}" <>
      "--cookie" <> cookie <> List.append(&1, String, Text.choose(List<String>, head, ["--head"], ["--request", method]),
      List.append(&1, String, header_args(request_headers), List.append(&1, String, form_args(fields), [base ++ path]))))
    Probe.expect(String.eq(actual, status), method ++ " " ++ path ++ " expected " ++ status ++ ", got " ++ actual)
    hs : String <- Host.read(headers)
    text : String <- Lex.select(IO(String), head, _ => do IO<String>: return "", _ => Host.read(file))
    +response : Reply = Reply{hs, text}
    Probe.expect(Bool.not(String.eq(status, "204")) ||
      (String.is_empty(body(response)) && String.is_empty(header(response, "location")) && String.is_empty(header(response, "hx-location"))),
      method ++ " " ++ path ++ " expected no body or redirect on 204")
    remember(state ++ ".cookie", first(Text.split_first(header(response, "set-cookie"), ';')))
    remember(state ++ ".csrf", Maybe.default(&2, String, List.head(&2, String, values(body(response), token_field())), ""))
    return response

def request(client: Client, method: String, path: String, fields: List<&2, String>, status: String) -> IO(Reply):
  request_with_headers(client, method, path, fields, [], status)

def get(client: Client, path: String, status: String) -> IO(Reply):
  request(client, "GET", path, [], status)

def page(client: Client, path: String) -> IO(String):
  do IO<String>:
    r : Reply <- get(client, path, "200")
    return body(r)

def post(+client: Client, path: String, fields: List<&2, String>, status: String) -> IO(Reply):
  do IO<Reply>:
    token : String <- saved(client, "csrf")
    request(client, "POST", path, ("_csrf=" ++ token) <> fields, status)

def delete(+client: Client, path: String, status: String) -> IO(Reply):
  do IO<Reply>:
    token : String <- saved(client, "csrf")
    request_with_headers(client, "DELETE", path, [], ["X-CSRF-Token: " ++ token], status)

def contains(+page: String, +fragment: String, expected: Bool) -> IO(Unit):
  Probe.expect(U32.is_eq(Bool.to_u32(String.contains(page, fragment)), Bool.to_u32(expected)), "Unexpected page content for " ++ fragment)
