import Base
import ../libs/html/Html.bend as Html
import ../libs/http/Http.bend as Http
import ../libs/http/Text.bend as Text
import ../src/Bwf/Action.bend as Action
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/ErrorPage.bend as ErrorPage
import ../src/Bwf/Layout.bend as Layout
import ../src/Bwf/PageRouter.bend as Pages

def check(ok: Bool, name: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ name)
    case False{}: IO.die(Unit, 1, "FAIL " ++ name)

def render(layers: List<&1, Layout.Layer>, +headers: List<&2, Text.Field>, response: Controller.Response) -> IO(Http.Response):
  do IO<Http.Response>:
    prepared : Controller.Response <- Layout.apply(layers, headers, response)
    return Controller.finish_with_errors(~(body => body), ErrorPage.defaults(), headers, prepared)

def root() -> Layout.Layer:
  Layout.Layer{"root", Some{body => Layout.pure(Html.page("Root", [body]))}, None{}, None{}}

def title(value: String) -> Html.Html:
  Html.Element{"title", [], [Html.BwfTextNode{value}]}

def nested(body: Html.Html) -> IO(Html.Html):
  do IO<Html.Html>:
    return Html.Fragment{[Html.Element{"head", [], [title("Nested"), Html.Void{"link", []}]}, Html.Element{"section", [], [body]}]}

def page() -> Controller.Response:
  Controller.render(Html.Fragment{[Html.Element{"head", [], [title("Page")]}, Html.Element{"main", [], []}, Html.Void{"hr", []}]})

def composition(wire: Http.Response) -> IO(Unit):
  Http.Response{status, _, +body} = wire
  check(U32.is_eq(status, 200) && String.contains(body, "<!doctype html><html data-bwf-root=\"root\"") &&
    String.contains(body, "<link><title>Page</title></head><body><section data-bwf-layout=\"a&amp;b\"><main data-bwf-page=\"\"></main><hr data-bwf-page=\"\"></section></body></html>") &&
    Bool.not(String.contains(body, "Root") || String.contains(body, "Nested")), "nested IO and pure layouts merge heads, keep the page title and expose escaped navigation identities")

def default_document(wire: Http.Response) -> IO(Unit):
  Http.Response{_, _, +body} = wire
  check(String.contains(body, "<!doctype html><html data-bwf-root=\"bwf:default\"") &&
    String.contains(body, "<title>Page</title></head><body><nav data-bwf-layout=\"menu\"></nav><main data-bwf-page=\"\"></main><hr data-bwf-page=\"\"></body></html>"),
    "default document keeps the head and marks sibling layout and page elements independently")

def missing() -> Controller.Response:
  Controller.FrameworkError{ErrorPage.NotFound{}, [Text.Field{"Vary", "Cookie"}], Some{"token"}}

def section() -> Layout.Layer:
  Layout.Layer{"section", Some{body => Layout.pure(Html.Element{"aside", [], [body]})},
    Some{_ => Html.Element{"h1", [], [Html.BwfTextNode{"Local missing"}]}}, Some{_ => Html.BwfTextNode{"Section failed"}}}

def local_missing(wire: Http.Response) -> IO(Unit):
  Http.Response{status, headers, +body} = wire
  check(U32.is_eq(status, 404) && String.eq(Text.value_or(Text.lookup(headers, "Vary"), ""), "Accept, Cookie") &&
    String.contains(body, "<meta name=\"bwf-csrf\" content=\"token\">") &&
    String.contains(body, "<aside data-bwf-layout=\"section\"><h1 data-bwf-page=\"\">Local missing</h1></aside></body>"),
    "nearest 404 inherits its own and parent layouts, response headers and CSRF context")

def explicit(wire: Http.Response) -> IO(Unit):
  Http.Response{status, headers, body} = wire
  check(U32.is_eq(status, 404) && String.contains(body, "Local missing") &&
    String.eq(Text.value_or(Text.lookup(headers, "Vary"), ""), "Cookie"),
    "an explicit HTML 404 follows its action contract even for a JSON-preferring client")

def broken() -> Layout.Layer:
  Layout.Layer{"broken", Some{_ => Action.Task{do IO<Result<&1, &1, ErrorPage.Error, Html.Html>>: return Fail{ErrorPage.Internal{}}}},
    None{}, Some{_ => Html.BwfTextNode{"Wrong error"}}}

def parent_error(wire: Http.Response) -> IO(Unit):
  Http.Response{status, _, +body} = wire
  check(U32.is_eq(status, 500) && String.contains(body, "<aside data-bwf-layout=\"section\">Section failed</aside>") &&
    Bool.not(String.contains(body, "Page") || String.contains(body, "Wrong error")),
    "a layout failure replaces the action status and discards its head before using a parent error view")

def inline(wire: Http.Response) -> IO(Unit):
  Http.Response{status, _, body} = wire
  check(U32.is_eq(status, 404) && String.contains(body, "<body>Missing page</body>"),
    "an action's own HTML 404 retains its status, body and inline whitespace")

def expect(wire: Http.Response, expected: U32, text: String, name: String) -> IO(Unit):
  Http.Response{status, _, body} = wire
  check(U32.is_eq(status, expected) && String.eq(body, text), name)

def unreachable() -> Layout.Layer:
  Layout.Layer{"outer", Some{_ => Layout.lift(IO.die(Html.Html, 1, "unexpected outer layout"))},
    Some{_ => Html.BwfTextNode{"Missing"}}, Some{_ => Html.BwfTextNode{"Error"}}}

def destination(page: Maybe<&2, Pages.Target>) -> String:
  match page:
    case Some{Pages.Target{_, path}}: path
    case None{}: ""

def origin(+referer: String) -> String:
  wire : Http.Request = Http.Request{"POST", "/topics/a%20b/comments", [],
    [Text.Field{"host", "journal.test"}, Text.Field{"origin", "https://journal.test"}, Text.Field{"referer", referer}], ""}
  options = Pages.targets([Pages.Owner{"/topics/:slug/comments", "/topics/:slug"},
    Pages.Owner{"/topics/:slug/comments", "/read/:slug"}, Pages.Owner{"/other", "/admin"}],
    "/topics/:slug/comments", [Text.Field{"slug", "a b"}])
  destination(Pages.page_request(wire, options))

def form_origins() -> IO(Unit):
  do IO<Unit>:
    check(String.eq(origin("https://journal.test/read/a%20b?page=2"), "/read/a%20b"),
      "a shared form selects its GET with the submitted path captures")
    check(String.is_empty(origin("")) && String.is_empty(origin("https://journal.test/read/other")) &&
      String.is_empty(origin("https://journal.test/admin")) && String.is_empty(origin("https://journal.test.invalid/read/a%20b")) &&
      String.is_empty(origin("http://journal.test/read/a%20b")), "an ambiguous POST cannot choose an unrelated page")
    check(String.eq(Text.value_or(Text.lookup(Pages.query_fields(("/read", "q=a+b"), "/read"), "q"), ""), "a b") &&
      List.is_empty(&2, Text.Field, Pages.query_fields(("/elsewhere", "q=a+b"), "/read")), "restore only the selected page's query")

def main() -> IO(Unit):
  do IO<Unit>:
    form_origins()
    wire : Http.Response <- render([Layout.Layer{"a&b", Some{body => Layout.lift(nested(body))}, None{}, None{}}, root()], [], page())
    composition(wire)
    fallback : Http.Response <- render([Layout.Layer{"menu", Some{body => Layout.pure(Html.Fragment{[Html.Element{"nav", [], []}, body]})}, None{}, None{}}], [], page())
    default_document(fallback)
    error : Http.Response <- render([Layout.Layer{"deep", Some{body => Layout.lift(nested(body))}, None{}, None{}}, section(), root()], [], missing())
    local_missing(error)
    requested : Http.Response <- render([section()], [Text.Field{"Accept", "application/json"}], Controller.WithStatus{404, missing()})
    explicit(requested)
    failure : Http.Response <- render([broken(), section(), root()], [], Controller.WithStatus{422, page()})
    parent_error(failure)
    supplied : Http.Response <- render([root()], [], Controller.WithStatus{404, Controller.render(Html.Fragment{[
      Html.BwfTextNode{"Missing"}, Html.BwfTextNode{" "}, Html.BwfTextNode{"page"}]})})
    inline(supplied)
    standalone : Http.Response <- render([unreachable()], [], Controller.render(Html.page("Only", [])))
    expect(standalone, 200, Html.render(Html.page("Only", [])), "standalone action documents bypass layouts")
    own_root : Http.Response <- render([root(), unreachable()], [], page())
    expect(own_root, 200, "<!doctype html><html data-bwf-root=\"root\" lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Page</title></head><body><main data-bwf-page=\"\"></main><hr data-bwf-page=\"\"></body></html>", "document roots stop composition")
    fragment : Http.Response <- render([unreachable()], [], Controller.WithStatus{422, Controller.render_fragment(Html.Element{"p", [], []})})
    expect(fragment, 422, "<p></p>", "fragment bypasses layouts")
    raw : Http.Response <- render([unreachable()], [], Controller.text(500, "Unavailable"))
    expect(raw, 500, "Unavailable", "raw action errors bypass layouts")
    skip : Http.Response <- render([unreachable()], [], Controller.unchanged())
    expect(skip, 204, "", "unchanged bypasses layouts")
    json : Http.Response <- render([unreachable()], [Text.Field{"Accept", "application/json"}], missing())
    expect(json, 404, "{\"statusCode\":404,\"message\":\"Not found\"}", "JSON errors bypass HTML views and layouts")
    plain : Http.Response <- render([broken(), unreachable()], [Text.Field{"Accept", "text/plain"}], page())
    expect(plain, 500, "Request failed", "layout failures honor Accept")
    empty : Http.Response <- render([unreachable()], [Text.Field{"Accept", "application/xml"}], Controller.server_error())
    expect(empty, 500, "", "an unacceptable error has an empty response body")
    last : Http.Response <- render([broken(), broken()], [], page())
    expect(last, 500, Html.render(Html.page("Something went wrong", [Html.Element{"h1", [], [Html.BwfTextNode{"Something went wrong"}]}])),
      "failure of the last available error layout returns a standalone framework 500")
