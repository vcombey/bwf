import Base
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http
import ../../libs/html/Html.bend as Html
import ./Route.bend as Route
import ./Controller.bend as Controller
import ./ErrorPage.bend as ErrorPage
import ./ServerLog.bend as Log
import ./Form.bend as Form

type Endpoint is Type:
  Endpoint{method: String, pattern: String, run: Controller.Config -> List<&2, Text.Field> -> Http.Request -> IO(Controller.Response)}
  CheckedEndpoint{method: String, pattern: String, prepare: Controller.Config -> List<&2, Text.Field> -> Http.Request -> Maybe<&1, Unit -> IO(Controller.Response)>}

type Candidate is Type:
  Candidate{method: String, pattern: String, run: Unit -> IO(Controller.Response)}

type Selection is Type:
  Selected{run: Unit -> IO(Controller.Response)}
  Alternatives{methods: List<&2, String>, head: Maybe<&1, Unit -> IO(Controller.Response)>}

def not_found() -> Controller.Response:
  Controller.FrameworkError{ErrorPage.NotFound{}, [], None{}}

def decoded(~A: Data, handler: Controller.Config -> A -> Http.Request -> IO(Controller.Response), result: Result<&2, &2, String, A>, config: Controller.Config, request: Http.Request) -> IO(Controller.Response):
  match result:
    case Done{params}: handler(config, params, request)
    case Fail{_}:
      do IO<Controller.Response>:
        return not_found()

def prepare(~A: Data, handler: Controller.Config -> A -> Http.Request -> IO(Controller.Response), result: Result<&2, &2, String, A>, config: Controller.Config, request: Http.Request) -> Maybe<&1, Unit -> IO(Controller.Response)>:
  match result:
    case Done{params}: Some{unit => handler(config, params, request)}
    case Fail{_}: None{}

# Specialize the parameter type, then capture each route and handler once.
def bind_runtime(~A: Data, route: Route.Route<A>, handler: Controller.Config -> A -> Http.Request -> IO(Controller.Response)) -> Endpoint:
  Route.Route{method, pattern, decode, _} = route
  CheckedEndpoint{method, pattern, config => fields => request => prepare(~A, handler, decode(fields), config, request)}

def bind(~A: Data, ~route: Route.Route<A>, ~handler: Controller.Config -> A -> Http.Request -> IO(Controller.Response)) -> Endpoint:
  bind_runtime(~A, route, handler)

def handled_by(~A: Data, ~route: Route.Route<A>, ~handler: Controller.Config -> A -> IO(Controller.Response)) -> Endpoint:
  bind_runtime(~A, route, (config => params => request => handler(config, params)))

def with_session(~A: Data, ~route: Route.Route<A>, ~handler: Controller.Context -> A -> IO(Controller.Response)) -> Endpoint:
  bind_runtime(~A, route, (config => params => request => Controller.with_session(config, request, context => handler(context, params))))

def signed_in(~A: Data, ~route: Route.Route<A>, ~handler: Controller.SignedIn -> A -> IO(Controller.Response)) -> Endpoint:
  bind_runtime(~A, route, (config => params => request => Controller.with_user(config, request, context => handler(context, params))))

def form_value(~A: Data, ~F: Data, ~C: Data, handler: C -> A -> F -> IO(Controller.Response), result: Result<&2, &2, String, F>, context: C, params: A) -> IO(Controller.Response):
  match result:
    case Done{form}: handler(context, params, form)
    case Fail{error}:
      do IO<Controller.Response>:
        return Controller.text(422, error)

def form(~A: Data, ~F: Data, ~route: Route.Route<A>, ~decode: List<&2, Text.Field> -> Result<&2, &2, String, F>, ~handler: Controller.Context -> A -> F -> IO(Controller.Response)) -> Endpoint:
  bind_runtime(~A, route, (config => params => request => Controller.with_form(config, request, context => fields =>
    form_value(~A, ~F, ~Controller.Context, handler, decode(fields), context, params))))

def protected_form(~A: Data, ~F: Data, route: Route.Route<A>, decode: List<&2, Text.Field> -> Result<&2, &2, String, F>, handler: Controller.SignedIn -> A -> F -> IO(Controller.Response)) -> Endpoint:
  bind_runtime(~A, route, (config => params => request => Controller.with_form(config, request, context => fields =>
    Controller.require_user(context, user => form_value(~A, ~F, ~Controller.SignedIn, handler, decode(fields), user, params)))))

def signed_in_form(~A: Data, ~F: Data, ~route: Route.Route<A>, ~decode: List<&2, Text.Field> -> Result<&2, &2, String, F>, ~handler: Controller.SignedIn -> A -> F -> IO(Controller.Response)) -> Endpoint:
  protected_form(~A, ~F, route, decode, handler)

def no_fields(fields: List<&2, Text.Field>) -> Result<&2, &2, String, Unit>:
  Done{Unit{}}

def is_capture(segment: String) -> Bool:
  String.starts_with(segment, ":")

def compare_segments(left_capture: Bool, right_capture: Bool, tail: Bool) -> Bool:
  match left_capture right_capture:
    case False{} True{}: True{}
    case True{} False{}: False{}
    case _ _: tail

def more_specific(left: List<&2, String>, right: List<&2, String>) -> Bool:
  match left right:
    case a <> xs b <> ys: compare_segments(is_capture(a), is_capture(b), more_specific(xs, ys))
    case _ _: False{}

def order_candidates(later_first: Bool, current: Candidate, later: Candidate, rest: List<&1, Candidate>) -> List<&1, Candidate>:
  match later_first:
    case True{}: later <> current <> rest
    case False{}: current <> later <> rest

# Keep the most specific matching path at the head, preserving binding order on ties.
def add_candidate(current: Candidate, others: List<&1, Candidate>) -> List<&1, Candidate>:
  match current others:
    case item Nil{}: [item]
    case Candidate{method, +pattern, action} Candidate{verb, +path, run} <> rest:
      order_candidates(more_specific(String.split(path, '/'), String.split(pattern, '/')),
        Candidate{method, pattern, action}, Candidate{verb, path, run}, rest)

def candidate(captures: Result<&2, &2, String, List<&2, Text.Field>>, method: String, pattern: String, run: Controller.Config -> List<&2, Text.Field> -> Http.Request -> IO(Controller.Response), config: Controller.Config, request: Http.Request, rest: List<&1, Candidate>) -> List<&1, Candidate>:
  match captures:
    case Fail{_}: rest
    case Done{fields}: add_candidate(Candidate{method, pattern, unit => run(config, fields, request)}, rest)

def prepared(run: Maybe<&1, Unit -> IO(Controller.Response)>, method: String, pattern: String, rest: List<&1, Candidate>) -> List<&1, Candidate>:
  match run:
    case None{}: rest
    case Some{action}: add_candidate(Candidate{method, pattern, action}, rest)

def checked_candidate(captures: Result<&2, &2, String, List<&2, Text.Field>>, method: String, pattern: String, check: Controller.Config -> List<&2, Text.Field> -> Http.Request -> Maybe<&1, Unit -> IO(Controller.Response)>, config: Controller.Config, request: Http.Request, rest: List<&1, Candidate>) -> List<&1, Candidate>:
  match captures:
    case Fail{_}: rest
    case Done{fields}: prepared(check(config, fields, request), method, pattern, rest)

def candidates(endpoints: List<&1, Endpoint>, +config: Controller.Config, +request: Http.Request, +path: List<&2, String>) -> List<&1, Candidate>:
  match endpoints:
    case Nil{}: []
    case CheckedEndpoint{method, +pattern, check} <> rest:
      checked_candidate(Route.capture(String.split(pattern, '/'), path), method, pattern, check, config, request, candidates(rest, config, request, path))
    case Endpoint{method, +pattern, run} <> rest:
      candidate(Route.capture(String.split(pattern, '/'), path), method, pattern, run, config, request, candidates(rest, config, request, path))

def add_method(+method: String, +methods: List<&2, String>) -> List<&2, String>:
  Text.choose(List<&2, String>, List.contains(~String, ~String.eq, methods, method), methods, method <> methods)

def allow_method(+method: String, +methods: List<&2, String>) -> List<&2, String>:
  add_method(method, Text.choose(List<&2, String>, String.eq(method, "GET"), add_method("HEAD", methods), methods))

def consider(same_path: Bool, exact_method: Bool, head_fallback: Bool, method: String, run: Unit -> IO(Controller.Response), later: Selection) -> Selection:
  match same_path exact_method head_fallback later:
    case False{} _ _ found: found
    case True{} True{} _ _: Selected{run}
    case True{} False{} _ Selected{found}: Selected{found}
    case True{} False{} True{} Alternatives{allowed, _}:
      Alternatives{allow_method(method, allowed), Some{run}}
    case True{} False{} False{} Alternatives{allowed, head}:
      Alternatives{allow_method(method, allowed), head}

def select_method(routes: List<&1, Candidate>, +pattern: String, +method: String) -> Selection:
  match routes:
    case Nil{}: Alternatives{[], None{}}
    case Candidate{+verb, path, run} <> rest:
      consider(String.eq(pattern, path), String.eq(method, verb), String.eq(method, "HEAD") && String.eq(verb, "GET"),
        verb, run, select_method(rest, pattern, method))

def respond(selection: Selection) -> IO(Controller.Response):
  match selection:
    case Selected{run}: run(Unit{})
    case Alternatives{_, Some{run}}: run(Unit{})
    case Alternatives{methods, None{}}:
      do IO<Controller.Response>:
        return Controller.with_header(Text.Field{"Allow", String.join(methods, ", ")}, Controller.text(405, "Method not allowed"))

def select(routes: List<&1, Candidate>, method: String) -> IO(Controller.Response):
  match routes:
    case Nil{}:
      do IO<Controller.Response>:
        return not_found()
    case Candidate{verb, +pattern, run} <> rest:
      do IO<Controller.Response>:
        Log.route(pattern)
        respond(select_method(Candidate{verb, pattern, run} <> rest, pattern, method))

def dispatch_with_form_theme(~render_message: String -> Html.Html, layout: Html.Html -> Html.Html, views: ErrorPage.Views, endpoints: List<&1, Endpoint>, config: Controller.Config, +request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- select(candidates(endpoints, config, request, String.split(Http.request_path(request), '/')), Http.request_method(request))
    Controller.finish_live_with_layout(layout, views, Http.request_headers(request), Controller.style_validation(~render_message, response))

def dispatch_with_layout(layout: Html.Html -> Html.Html, views: ErrorPage.Views, endpoints: List<&1, Endpoint>, config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  dispatch_with_form_theme(~Form.inline_error, layout, views, endpoints, config, request)

def dispatch_with_errors(~layout: Html.Html -> Html.Html, views: ErrorPage.Views, endpoints: List<&1, Endpoint>, config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  dispatch_with_layout(layout, views, endpoints, config, request)

def dispatch(~layout: Html.Html -> Html.Html, endpoints: List<&1, Endpoint>, config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  dispatch_with_errors(~layout, ErrorPage.defaults(), endpoints, config, request)
