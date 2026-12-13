import Base
import ../libs/http/Accept.bend as Accept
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

def media(result: Maybe<&2, Accept.Representation>) -> String:
  match result:
    case Some{Accept.Html{}}: "html"
    case Some{Accept.Json{}}: "json"
    case None{}: "406"

def accepts(header: String, expected: String) -> Bool:
  String.eq(media(Accept.preferred([Text.Field{"Accept", header}])), expected)

def form_body(n: Nat, acc: String) -> String:
  match n:
    case 0n: acc
    case 1n+rest: form_body(rest, SCon{'a', acc})

def form_decoded(result: Result<&2, &2, String, List<&2, Text.Field>>) -> Bool:
  match result:
    case Done{Text.Field{"tag", "a+b=c"} <> Text.Field{"tag", "a & b"} <> Text.Field{"empty", ""} <> Text.Field{"body", body} <> Nil{}}:
      Nat.is_eq(String.length(body), 20001n)
    case _: False{}

def main() -> IO(Unit):
  do IO<Unit>:
    check(form_decoded(Text.form("tag=a%2Bb=c&tag=a+%26+b&empty&body=" ++ form_body(20001n, ""))), "long form body, escaped separators and repeated keys")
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
    check(decoded(Json.render(Json.Obj{[("title", Json.Str{"é\n\""})]}), "{\"title\":\"é\\n\\\"\"}"), "JSON escaping")
    check(String.contains(Http.render(Http.text(200, "é"), True{}), "Content-Length: 2\r\n"), "HEAD representation length")
    check(String.eq(media(Accept.preferred([])), "html") && accepts("*/*", "html") &&
      accepts("application/json, text/html", "html"), "Accept defaults to HTML")
    check(accepts("TEXT/HTML;q=0.3, application/json;q=0.8", "json") &&
      accepts("application/json, */*", "json") &&
      accepts("text/*;q=1, text/html;q=0, application/*;q=0.1", "json"), "Accept weights and specificity")
    check(accepts("text/html;charset=\"utf-8\";q=0, text/html, application/json;q=0.1", "json") &&
      accepts("text/html;custom=\"x;y,z\", application/json", "json"), "Accept media parameters")
    check(accepts("application/xml", "406") && accepts("text/html;q=0, application/json;q=0", "406") &&
      accepts("text/html;q=1.1, application/json;q=0.4", "json"), "Accept excludes unacceptable ranges")
    check(String.eq(media(Accept.preferred([Text.Field{"accept", "text/html;q=0.2"}, Text.Field{"accept", "application/json"}])), "json"),
      "Accept combines repeated headers")
