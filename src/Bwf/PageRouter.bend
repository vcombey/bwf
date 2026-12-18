import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/html/Html.bend as Html
import ./Controller.bend as Controller
import ./Form.bend as Form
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

# A submitted form can only redisplay a GET known to contain its POST action.
type Owner is Data:
  Owner{post: String, page: String}

type Target is Data:
  Target{pattern: String, path: String}

def add_target(active: Bool, page: String, result: Result<&2, &2, String, List<&2, String>>, tail: List<&2, Target>) -> List<&2, Target>:
  match active result:
    case True{} Done{parts}: Target{page, String.join(parts, "/")} <> tail
    case _ _: tail

def targets(owners: List<&2, Owner>, +post: String, +fields: List<&2, Text.Field>) -> List<&2, Target>:
  match owners:
    case Nil{}: []
    case Owner{route, +page} <> rest:
      add_target(String.eq(post, route), page, Route.segments(String.split(page, '/'), fields), targets(rest, post, fields))

# A same-origin referrer can distinguish pages and restore their query.
# It never supplies the destination path or the values of path parameters.
def local_url(+wire: Http.Request, header: String) -> String:
  +host = Text.value_or(Http.header(wire, "host"), "")
  +url = Text.value_or(List.head(&2, String, String.split(Text.value_or(Http.header(wire, header), ""), '#')), "")
  +base = Text.choose(String, String.starts_with(url, "https://"), "https://", "http://") ++ host
  +sender = Text.value_or(Http.header(wire, "origin"), base)
  Text.choose(String, Bool.not(String.is_empty(host)) && String.eq(base, sender) && String.starts_with(url, base ++ "/"),
    String.drop(url, String.length(base)), "")

def origin(+wire: Http.Request) -> String:
  +current = local_url(wire, "hx-current-url")
  htmx = String.eq(Text.value_or(Http.header(wire, "hx-request"), ""), "true")
  Text.choose(String, htmx && Bool.not(String.is_empty(current)), current, local_url(wire, "referer"))

def destination(options: List<&2, Target>, +path: String) -> Maybe<&2, Target>:
  match options:
    case Nil{}: None{}
    case Target{pattern, +url} <> rest:
      Text.choose(Maybe<&2, Target>, String.eq(url, path), Some{Target{pattern, url}}, destination(rest, path))

def prefer_source(source: Maybe<&2, Target>, fallback: Maybe<&2, Target>) -> Maybe<&2, Target>:
  match source:
    case Some{item}: Some{item}
    case None{}: fallback

def page_request(+wire: Http.Request, options: List<&2, Target>) -> Maybe<&2, Target>:
  match options:
    case item <> Nil{}: Some{item}
    case +rest:
      path = Text.value_or(List.head(&2, String, String.split(origin(wire), '?')), "")
      prefer_source(destination(rest, path), destination(rest, Http.request_path(wire)))

def page_query(value: Result<&2, &2, String, List<&2, Text.Field>>) -> List<&2, Text.Field>:
  match value:
    case Done{fields}: fields
    case Fail{_}: []

def query_fields(parts: String & String, path: String) -> List<&2, Text.Field>:
  (source, query) = parts
  Text.choose(List<&2, Text.Field>, String.eq(source, path), page_query(Text.form(query)), [])

def page_headers(fields: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match fields:
    case Nil{}: []
    case Text.Field{+name, value} <> rest:
      +tail = page_headers(rest)
      Text.choose(List<&2, Text.Field>, List.contains(~String, ~String.eq, ["host", "cookie", "authorization", "accept-language"], name),
        Text.Field{name, value} <> tail, tail)

def page_candidates(pages: List<&2, String>, +fields: List<&2, Text.Field>) -> List<&2, Target>:
  match pages:
    case Nil{}: []
    case +page <> rest:
      add_target(True{}, page, Route.segments(String.split(page, '/'), fields), page_candidates(rest, fields))

def submitted_html(found: Maybe<&2, Html.Html>, +wire: Http.Request, nodes: List<&2, Html.Html>,
                   +headers: List<&2, Text.Field>, +csrf: Maybe<&2, String>) -> Controller.Response:
  match found:
    case None{}: Controller.text(500, "The GET page did not render the submitted form")
    case Some{form}:
      preview = Maybe.is_some(&2, String, Http.header(wire, "bwf-validate"))
      Text.choose(Controller.Response, Form.fragment_only(wire),
        Controller.WithStatus{Text.choose(U32, preview, 200, 422), Controller.Fragment{form, headers, csrf}},
        Controller.WithStatus{422, Controller.Page{Html.Fragment{nodes}, headers, csrf}})

# Only a successful GET supplies markup. Preserve redirects and errors as-is.
def submitted_response(+wire: Http.Request, values: List<&2, Text.Field>, errors: List<&2, String>,
                       response: Controller.Response) -> Controller.Response:
  match response:
    case Controller.WithStatus{200, Controller.Page{body, headers, csrf}}:
      +path = Http.request_path(wire)
      +nodes = Form.fill_page([body], path, values, errors)
      submitted_html(Form.find_form(nodes, path), wire, nodes, headers, csrf)
    case other: other

def submitted_target(target: Maybe<&2, Target>, config: Controller.Config, +wire: Http.Request,
                     values: List<&2, Text.Field>, errors: List<&2, String>, routes: List<&1, Router.Endpoint>) -> IO(Controller.Response):
  match target:
    case None{}: IO.pure(Controller.Response, Controller.text(400, "Cannot identify the form page"))
    case Some{Target{pattern, +path}}:
      fields = query_fields(Text.split_first(origin(wire), '?'), path)
      get : Http.Request = Http.Request{"GET", path, fields, Text.Field{"accept", "text/html"} <> page_headers(Http.request_headers(wire)), ""}
      choices = Router.candidates(routes, config, get, String.split(path, '/'))
      do IO<Controller.Response>:
        response : Controller.Response <- Router.respond(Router.select_method(choices, pattern, "GET"))
        return submitted_response(wire, values, errors, response)

def submitted(config: Controller.Config, +wire: Http.Request, pattern: String, pages: List<&2, String>,
              values: List<&2, Text.Field>, errors: List<&2, String>, routes: List<&1, Router.Endpoint>) -> IO(Controller.Response):
  fields = Route.capture(String.split(pattern, '/'), String.split(Http.request_path(wire), '/'))
  target = page_request(wire, page_candidates(pages, page_query(fields)))
  submitted_target(target, config, wire, values, errors, routes)

def replace(nodes: List<&2, Html.Html>, +path: String, +form: Html.Html) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Element{"form", attrs, children} <> rest:
      +node : Html.Html = Html.Element{"form", attrs, children}
      Text.choose(Html.Html, Maybe.is_some(&2, Html.Html, Form.find_form([node], path)), form, node) <> replace(rest, path, form)
    case Html.Element{tag, attrs, children} <> rest:
      Html.Element{tag, attrs, replace(children, path, form)} <> replace(rest, path, form)
    case Html.Fragment{children} <> rest: Html.Fragment{replace(children, path, form)} <> replace(rest, path, form)
    case node <> rest: node <> replace(rest, path, form)

def insert(response: Controller.Response, +path: String, form: Html.Html, fallback: Unit -> IO(Controller.Response)) -> IO(Controller.Response):
  match response:
    case Controller.WithStatus{200, Controller.Page{+body, fields, csrf}}:
      found = Maybe.is_some(&2, Html.Html, Form.find_form([body], path))
      page : Html.Html = Html.Fragment{replace([body], path, form)}
      Text.choose(IO(Controller.Response), found, IO.pure(Controller.Response, Controller.WithStatus{422, Controller.Page{page, fields, csrf}}), fallback(Unit{}))
    case other: do IO<Controller.Response>: return other

def run_page(selection: Router.Selection, path: String, form: Html.Html, fallback: Unit -> IO(Controller.Response)) -> IO(Controller.Response):
  match selection:
    case Router.Alternatives{_, _}: fallback(Unit{})
    case Router.Selected{run}:
      do IO<Controller.Response>:
        response : Controller.Response <- run(Unit{})
        insert(response, path, form, fallback)

def redisplay(target: Maybe<&2, Target>, +wire: Http.Request, form: Html.Html, fallback: Unit -> IO(Controller.Response),
              config: Controller.Config, routes: Unit -> List<&1, Router.Endpoint>) -> IO(Controller.Response):
  match target:
    case None{}: fallback(Unit{})
    case Some{Target{pattern, +path}}:
      fields = query_fields(Text.split_first(origin(wire), '?'), path)
      get : Http.Request = Http.Request{"GET", path, fields, Text.Field{"accept", "text/html"} <> page_headers(Http.request_headers(wire)), ""}
      choices = Router.candidates(routes(Unit{}), config, get, String.split(path, '/'))
      run_page(Router.select_method(choices, pattern, "GET"), Http.request_path(wire), form, fallback)

def standalone(nodes: List<&2, Html.Html>, fields: Result<&2, &2, String, List<&2, Text.Field>>, owners: List<&2, Owner>,
               pattern: String, +wire: Http.Request) -> Maybe<&2, Target>:
  match nodes fields:
    case Html.Element{"form", +attrs, _} <> Nil{} Done{values}:
      +node : Html.Html = Html.Element{"form", attrs, []}
      invalid = String.eq(Text.value_or(Text.lookup(attrs, "data-bwf-invalid-form"), ""), "true")
      matches = Maybe.is_some(&2, Html.Html, Form.find_form([node], Http.request_path(wire)))
      Text.choose(Maybe<&2, Target>, invalid && matches, page_request(wire, targets(owners, pattern, values)), None{})
    case _ _: None{}

def feedback(method: String, result: Controller.Response, owners: List<&2, Owner>, +pattern: String, +wire: Http.Request,
             fallback: Unit -> IO(Controller.Response), config: Controller.Config, routes: Unit -> List<&1, Router.Endpoint>) -> IO(Controller.Response):
  match method result:
    case "POST" Controller.WithStatus{422, Controller.Page{+body, Nil{}, None{}}}:
      fields = Route.capture(String.split(pattern, '/'), String.split(Http.request_path(wire), '/'))
      redisplay(standalone(Html.flatten([body]), fields, owners, pattern, wire), wire, body, fallback, config, routes)
    case _ _: fallback(Unit{})

def form_page(owners: List<&2, Owner>, +pattern: String, +wire: Http.Request, action: IO(Controller.Response),
              render: IO(Controller.Response) -> IO(Controller.Response), config: Controller.Config,
              routes: Unit -> List<&1, Router.Endpoint>) -> IO(Controller.Response):
  do IO<Controller.Response>:
    +result : Controller.Response <- action
    feedback(Http.request_method(wire), result, owners, pattern, wire, _ => render(IO.pure(Controller.Response, result)), config, routes)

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
