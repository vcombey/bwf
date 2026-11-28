import Base
import ../libs/http/Text.bend as Text
import ../libs/http/Http.bend as Http
import ../libs/html/Html.bend as Html
import ../libs/json/Json.bend as Json
import ../src/Bwf/Route.bend as Route

def check(ok: Bool, name: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ name)
    case False{}: IO.die(Unit, 1, "FAIL " ++ name)

def decoded(value: Result<&2, &2, String, String>, expected: String) -> Bool:
  match value:
    case Done{x}: String.eq(x, expected)
    case Fail{e}: False{}

def rejected(value: Result<&2, &2, String, String>) -> Bool:
  match value:
    case Done{x}: False{}
    case Fail{e}: True{}

def slug(fields: List<&2, Text.Field>) -> Result<&2, &2, String, String>:
  Done{Text.value_or(Text.lookup(fields, "slug"), "")}

def article() -> Route.Route<String>:
  Route.Route{"GET", "/articles/:slug", slug, s => [Text.Field{"slug", s}]}

def wire(parts: String & String, head: String, body: String) -> Bool:
  (h, b) = parts
  String.eq(h, head) && String.eq(b, body)

def main() -> IO(Unit):
  do IO<Unit>:
    check(wire(Http.split_wire("a\r\r\n\r\nb\r\n\r\nc"), "a\r", "b\r\n\r\nc") && wire(Http.split_wire("é\r\n\r"), "é\r\n\r", ""), "first complete HTTP header boundary")
    check(String.eq(Html.escape("<a href=\"x\">'&"), "&lt;a href=&quot;x&quot;&gt;&#39;&amp;"), "HTML escaping")
    check(String.eq(Text.encode("café/😀"), "caf%C3%A9%2F%F0%9F%98%80"), "UTF-8 URL encoding")
    check(decoded(Text.decode("caf%C3%A9%2F%F0%9F%98%80", False{}), "café/😀"), "UTF-8 URL decoding")
    check(rejected(Text.decode("%C0%AF", False{})), "reject overlong UTF-8")
    check(rejected(Text.decode("%ED%A0%80", False{})), "reject surrogate")
    check(rejected(Text.decode("%FF", False{})), "reject invalid byte")
    check(rejected(Text.decode("%E2%82", False{})), "reject truncated UTF-8")
    check(U32.is_eq(Text.byte_length("café😀"), 9), "UTF-8 byte count")
    check(decoded(Route.path_to(String, article(), "a/b"), "/articles/a%2Fb"), "typed route encoding")
    check(decoded(Json.render(Json.Obj{[("title", Json.Str{"é\n\""})]}), "{\"title\":\"é\\u000A\\\"\"}"), "JSON escaping")
    check(String.contains(Http.render(Http.text(200, "é"), True{}), "Content-Length: 2\r\n"), "HEAD representation length")
