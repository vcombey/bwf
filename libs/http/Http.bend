import Base
import ./Text.bend as Text

type Request is Data:
  Request{method: String, path: String, query: List<&2, Text.Field>, headers: List<&2, Text.Field>, body: String}

type Response is Data:
  Response{status: U32, headers: List<&2, Text.Field>, body: String}

def text(status: U32, body: String) -> Response:
  Response{status, [Text.Field{"Content-Type", "text/plain; charset=utf-8"}], body}

def html(status: U32, body: String) -> Response:
  Response{status, [Text.Field{"Content-Type", "text/html; charset=utf-8"}], body}

def json(status: U32, body: String) -> Response:
  Response{status, [Text.Field{"Content-Type", "application/json; charset=utf-8"}], body}

def with_headers(fields: List<&2, Text.Field>, response: Response) -> Response:
  Response{status, headers, body} = response
  Response{status, List.append(&2, Text.Field, fields, headers), body}

def with_header(name: String, value: String, response: Response) -> Response:
  with_headers([Text.Field{name, value}], response)

def redirect(location: String) -> Response:
  Response{303, [Text.Field{"Location", location}], ""}

def header(request: Request, name: String) -> Maybe<&2, String>:
  Request{method, path, query, headers, body} = request
  Text.lookup(headers, String.to_lower(name))

def request_body(request: Request) -> String:
  Request{method, path, query, headers, body} = request
  body

def request_path(request: Request) -> String:
  Request{method, path, query, headers, body} = request
  path

def request_query(request: Request) -> List<&2, Text.Field>:
  Request{_, _, query, _, _} = request
  query

def request_headers(request: Request) -> List<&2, Text.Field>:
  Request{_, _, _, headers, _} = request
  headers

def request_method(request: Request) -> String:
  Request{method, path, query, headers, body} = request
  method

def safe_value(+s: String) -> Bool:
  Bool.not(String.contains(s, "\r") || String.contains(s, "\n") || String.contains(s, "\0"))

def header_chars(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{+c, rest}:
      (Char.is_alpha(c) || Char.is_digit(c) || String.contains("!#$%&'*+-.^_`|~", Char.show(c))) && header_chars(rest)

def header_name(+s: String) -> Bool:
  Bool.not(String.is_empty(s)) && header_chars(s)

def render_headers(xs: List<&2, Text.Field>) -> String:
  match xs:
    case Nil{}: ""
    case Text.Field{+name, +value} <> rest:
      Text.choose(String, header_name(name) && safe_value(value) && Bool.not(String.eq(String.to_lower(name), "content-length") || String.eq(String.to_lower(name), "connection") || String.eq(String.to_lower(name), "transfer-encoding")), name ++ ": " ++ value ++ "\r\n", "") ++ render_headers(rest)

def end_field(boundary: Bool, acc: String, fields: List<&2, String>) -> List<&2, String>:
  match boundary:
    case True{}: String.reverse(acc) <> fields
    case False{}: fields

# Header lines can reach 16 KiB. Base.String.split recurses once per
# character on the Bun stack, so scan the wire text in tail position.
def split_fields(raw: String, +separator: Char, +acc: String, fields: List<&2, String>) -> List<&2, String>:
  match raw:
    case SNil{}: List.reverse(&2, String, String.reverse(acc) <> fields)
    case SCon{+c, rest}:
      +boundary = Char.is_eq(c, separator)
      split_fields(rest, separator, Text.choose(String, boundary, "", SCon{c, acc}),
        end_field(boundary, acc, fields))

def close_token(token: String) -> Bool:
  String.eq(String.to_lower(String.take(String.trim(token), 6n)), "close")

def connection_close(connection: Bool, value: String) -> Bool:
  match connection:
    case False{}: False{}
    case True{}: List.any(~&2, ~String, ~close_token, split_fields(value, ',', "", []))

def close_field(field: Text.Field) -> Bool:
  Text.Field{name, value} = field
  connection_close(String.eq(String.to_lower(name), "connection"), value)

def wants_close(fields: List<&2, Text.Field>) -> Bool:
  List.any(~&2, ~Text.Field, ~close_field, fields)

def render_connection(response: Response, +head: Bool, keep: Bool) -> String:
  Response{+status, headers, +body} = response
  +no_content = U32.is_eq(status, 204)
  +empty = no_content || U32.is_eq(status, 304) || U32.is_lt(status, 200)
  "HTTP/1.1 " ++ U32.show(status) ++ " Response\r\n" ++ render_headers(headers) ++
    Text.choose(String, no_content, "", "Content-Length: " ++ U32.show(Text.choose(U32, empty, 0, Text.byte_length(body))) ++ "\r\n") ++
    Text.choose(String, keep, "\r\n", "Connection: close\r\n\r\n") ++ Text.choose(String, head || empty, "", body)

def render(response: Response, head: Bool) -> String:
  render_connection(response, head, False{})

# Match the boundary with word comparisons. Nested character patterns expand
# each character into a 32-bit constructor tree in Bend's native backend.
def split_wire_at(raw: String, reversed: String, boundary: Bool) -> String & String:
  match raw boundary:
    case body True{}: (String.reverse(reversed), String.drop(body, 4n))
    case SNil{} False{}: (String.reverse(reversed), "")
    case SCon{c, +rest} False{}:
      split_wire_at(rest, SCon{c, reversed}, String.starts_with(rest, "\r\n\r\n"))

def split_wire(+raw: String) -> String & String:
  split_wire_at(raw, "", String.starts_with(raw, "\r\n\r\n"))

def parse_header(parts: String & String) -> Result<&2, &2, String, Text.Field>:
  (+name, +value) = parts
  Text.choose(Result<&2, &2, String, Text.Field>, header_name(name) && safe_value(String.trim(value)), Done{Text.Field{String.to_lower(name), String.trim(value)}}, Fail{"Invalid header"})

def parse_headers(lines: List<&2, String>) -> Result<&2, &2, String, List<&2, Text.Field>>:
  match lines:
    case Nil{}: Done{[]}
    case +h <> t:
      do Result<&2, &2, String, List<&2, Text.Field>>:
        field : Text.Field <- Text.choose(Result<&2, &2, String, Text.Field>, String.contains(h, ":"), parse_header(Text.split_first(String.trim_end(h), ':')), Fail{"Missing header colon"})
        rest : List<&2, Text.Field> <- parse_headers(t)
        return field <> rest

def request_target(method: String, parts: String & String, headers: List<&2, Text.Field>, body: String) -> Result<&2, &2, String, Request>:
  (+path, query) = parts
  do Result<&2, &2, String, Request>:
    fields : List<&2, Text.Field> <- Text.form(query)
    valid : String <- Text.decode(path, False{})
    return Request{method, path, fields, headers, body}

def parse_line(words: List<&2, String>, headers: List<&2, Text.Field>, body: String) -> Result<&2, &2, String, Request>:
  match words:
    case +method <> +target <> version <> Nil{}:
      Text.choose(Result<&2, &2, String, Request>, header_name(method) && String.starts_with(target, "/") && String.eq(version, "HTTP/1.1"), request_target(method, Text.split_first(target, '?'), headers, body), Fail{"Invalid request line"})
    case _: Fail{"Invalid request line"}

def parse_lines(lines: List<&2, String>, body: String) -> Result<&2, &2, String, Request>:
  match lines:
    case Nil{}: Fail{"Empty request"}
    case h <> t:
      do Result<&2, &2, String, Request>:
        headers : List<&2, Text.Field> <- parse_headers(t)
        parse_line(String.split(String.trim_end(h), ' '), headers, body)

def parse_parts(parts: String & String) -> Result<&2, &2, String, Request>:
  (headers, body) = parts
  parse_lines(split_fields(headers, '\n', "", []), body)

def parse(raw: String) -> Result<&2, &2, String, Request>:
  parse_parts(split_wire(raw))
