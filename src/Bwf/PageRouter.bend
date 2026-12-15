import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/html/Html.bend as Html
import ./Controller.bend as Controller
import ./Session.bend as Session
import ./ErrorPage.bend as ErrorPage
import ./Layout.bend as Layout
import ./Route.bend as Route
import ./Router.bend as Router

# Generated once per directory, in parent-first order. Only the chosen
# branch may construct layers. SQL is delayed until composition.
type Scope is Type:
  Scope{pattern: String, build: String -> List<&2, Text.Field> -> Maybe<&1, Layout.Layer>}

def selected(active: Bool, yes: Unit -> Maybe<&1, Layout.Layer>, no: Unit -> Maybe<&1, Layout.Layer>) -> Maybe<&1, Layout.Layer>:
  match active:
    case True{}: yes(Unit{})
    case False{}: no(Unit{})

def choose(actual: String, expected: String, yes: Unit -> Maybe<&1, Layout.Layer>, no: Unit -> Maybe<&1, Layout.Layer>) -> Maybe<&1, Layout.Layer>:
  selected(String.eq(actual, expected), yes, no)

def signed_in(reader: Maybe<&2, Controller.Context>) -> Maybe<&2, Controller.SignedIn>:
  match reader:
    case Some{Controller.Context{config, Session.Session{token, csrf, Some{+user}}}}:
      Some{Controller.SignedIn{Controller.database(config), user, Session.Session{token, csrf, Some{user}}}}
    case _: None{}

def prefix(+pattern: String, +path: String) -> Bool:
  String.is_empty(pattern) || String.eq(pattern, path) || String.starts_with(path, pattern ++ "/")

# For a routing miss, compare complete segments and keep the deepest known
# prefix. Static segments win ties as in Router.candidates.
def common(pattern: List<&2, String>, path: List<&2, String>) -> List<&2, String>:
  match pattern path:
    case +head <> rest value <> tail:
      Text.choose(List<&2, String>, Router.is_capture(head) || String.eq(head, value), head <> common(rest, tail), [])
    case _ _: []

def closest(patterns: List<&2, String>, +path: List<&2, String>, +best: List<&2, String>) -> String:
  match patterns:
    case Nil{}: String.join(best, "/")
    case pattern <> rest:
      +here = common(String.split(pattern, '/'), path)
      +n = List.length(&2, String, here)
      +m = List.length(&2, String, best)
      prefer = Nat.is_lt(m, n) || (Nat.is_eq(n, m) && Router.more_specific(here, best))
      closest(rest, path, Text.choose(List<&2, String>, prefer, here, best))

def captured(fields: Result<&2, &2, String, List<&2, Text.Field>>, key: String,
             build: String -> List<&2, Text.Field> -> Maybe<&1, Layout.Layer>) -> Maybe<&1, Layout.Layer>:
  match fields:
    case Fail{_}: None{}
    case Done{values}: build(key, values)

type Chain is Type:
  Open{items: List<&1, Layout.Layer>}
  Closed{items: List<&1, Layout.Layer>}

def add(layer: Maybe<&1, Layout.Layer>, acc: List<&1, Layout.Layer>) -> Chain:
  match layer:
    case None{}: Closed{acc}
    case Some{item}: Open{item <> acc}

def visit(active: Bool, +folder: String, build: String -> List<&2, Text.Field> -> Maybe<&1, Layout.Layer>,
          parts: List<&2, String>, acc: List<&1, Layout.Layer>) -> Chain:
  match active:
    case False{}: Open{acc}
    case True{}:
      +segments = String.split(folder, '/')
      +values = List.take(&2, String, parts, List.length(&2, String, segments))
      item = captured(Route.capture(segments, values), Text.choose(String, String.is_empty(folder), "routes", folder ++ "|" ++ String.join(values, "/")), build)
      add(item, acc)

def layers(scopes: List<&1, Scope>, +pattern: String, +parts: List<&2, String>, acc: Chain) -> List<&1, Layout.Layer>:
  match scopes acc:
    case _ Closed{items}: items
    case Nil{} Open{items}: items
    case Scope{+folder, build} <> rest Open{items}:
      layers(rest, pattern, parts, visit(prefix(folder, pattern), folder, build, parts, items))

def with_context(ctx: Maybe<&2, Controller.Context>, next: Controller.Context -> Maybe<&1, Layout.Layer>) -> Maybe<&1, Layout.Layer>:
  match ctx:
    case None{}: None{}
    case Some{value}: next(value)

def with_user(ctx: Maybe<&2, Controller.SignedIn>, next: Controller.SignedIn -> Maybe<&1, Layout.Layer>) -> Maybe<&1, Layout.Layer>:
  match ctx:
    case None{}: None{}
    case Some{value}: next(value)

# Apply a layout inside the action's access check. The session never leaves
# the callback and the ordinary router still owns cookies, CSRF and redirects.
def compose(scopes: List<&1, Scope>, pattern: String, +request: Http.Request,
            response: Controller.Response) -> IO(Controller.Response):
  chain = layers(scopes, pattern, String.split(Http.request_path(request), '/'), Open{[]})
  Layout.apply(chain, Http.request_headers(request), response)

def wrap(scopes: List<&1, Scope>, pattern: String, request: Http.Request,
         action: IO(Controller.Response)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    response : Controller.Response <- action
    compose(scopes, pattern, request, response)

# Routing misses and failed authorization can occur before an action runs.
def fallback(+response: Controller.Response, scopes: List<&1, Scope>, patterns: List<&2, String>,
             +request: Http.Request) -> IO(Controller.Response):
  match response:
    case Controller.FrameworkError{_, _, _}:
      pattern = closest(patterns, String.split(Http.request_path(request), '/'), [])
      compose(scopes, pattern, request, response)
    case _: do IO<Controller.Response>: return response

def vary_language(response: Http.Response) -> Http.Response:
  Http.Response{status, +headers, body} = response
  +kind = Text.value_or(Text.lookup(headers, "Content-Type"), "")
  Http.Response{status, Text.choose(List<&2, Text.Field>, String.starts_with(kind, "text/html"),
    Controller.response_header(Text.Field{"Vary", "Accept-Language"}, headers), headers), body}

def dispatch(~theme: String -> Html.Html, endpoints: List<&1, Router.Endpoint>, patterns: List<&2, String>,
             scopes: List<&1, Scope>, config: Controller.Config, +request: Http.Request) -> IO(Http.Response):
  parts = String.split(Http.request_path(request), '/')
  do IO<Http.Response>:
    result : Controller.Response <- Router.select(Router.candidates(endpoints, config, request, parts), Http.request_method(request))
    page : Controller.Response <- fallback(result, scopes, patterns, request)
    Controller.finish_live_with_layout(body => body, ErrorPage.defaults(), Http.request_headers(request),
      Controller.style_validation(~theme, page))
