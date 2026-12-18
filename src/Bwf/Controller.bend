import Base
import ./ServerLog.bend as Log
import ./LiveView.bend as LiveView
import ./ErrorPage.bend as ErrorPage
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http
import ../../libs/html/Html.bend as Html
import ../../libs/json/Json.bend as Json
import ../../libs/json/CheckedJson.bend as CheckedJson
import ../../libs/sql/Sql.bend as Sql
import ./Route.bend as Route
import ./Session.bend as Session
import ./Csrf.bend as Csrf
import ./Form.bend as Form
import ./Auth.bend as Auth

type Config is Data:
  Config{database: String, login_path: String, secure_cookies: Bool}

type Context is Data:
  Context{config: Config, session: Session.Session}

type SignedIn is Data:
  SignedIn{database: String, user_id: Session.UserId, session: Session.Session}

type Response is Data:
  Page{body: Html.Html, headers: List<&2, Text.Field>, csrf: Maybe<&2, String>}
  Fragment{body: Html.Html, headers: List<&2, Text.Field>, csrf: Maybe<&2, String>}
  WithStatus{status: U32, response: Response}
  FrameworkError{error: ErrorPage.Error, headers: List<&2, Text.Field>, csrf: Maybe<&2, String>}
  Raw{response: Http.Response}

def render(view: Html.Html) -> Response:
  Page{view, [], None{}}

def render_fragment(body: Html.Html) -> Response:
  Fragment{Html.fragment_body(body), [], None{}}

def raw(response: Http.Response) -> Response:
  Raw{response}

def unchanged() -> Response:
  raw(Http.Response{204, [Text.Field{"X-Bwf-Refresh", "skip"}], ""})

def text(status: U32, body: String) -> Response:
  raw(Http.text(status, body))

def at_status(status: U32, response: Http.Response) -> Http.Response:
  Http.Response{_, headers, body} = response
  Http.Response{status, headers, body}

def prepare_page(layout: Html.Html -> Html.Html, view: Html.Html, csrf: Maybe<&2, String>) -> Html.Html:
  Html.document(Csrf.protect_page(csrf, Html.apply_layout(layout, view)))

def split_vary(+field: Text.Field, tail: List<&2, String> & List<&2, Text.Field>) -> List<&2, String> & List<&2, Text.Field>:
  Text.Field{name, value} = field
  (+names, +headers) = tail
  Text.choose(List<&2, String> & List<&2, Text.Field>, String.eq(String.to_lower(name), "vary"),
    (List.append(&2, String, String.split(value, ','), names), headers), (names, field <> headers))

def vary_fields(fields: List<&2, Text.Field>) -> List<&2, String> & List<&2, Text.Field>:
  match fields:
    case Nil{}: ([], [])
    case field <> rest: split_vary(field, vary_fields(rest))

def vary_names(names: List<&2, String>, +seen: List<&2, String>, +labels: List<&2, String>) -> List<&2, String>:
  match names:
    case Nil{}: List.reverse(&2, String, labels)
    case name <> rest:
      +label = String.trim(name)
      +key = String.to_lower(label)
      +skip = String.is_empty(key) || List.contains(~String, ~String.eq, seen, key)
      vary_names(rest, Text.choose(List<&2, String>, skip, seen, key <> seen),
        Text.choose(List<&2, String>, skip, labels, label <> labels))

def merged_vary(value: String, fields: List<&2, String> & List<&2, Text.Field>) -> List<&2, Text.Field>:
  (prior, rest) = fields
  +names = vary_names(List.append(&2, String, String.split(value, ','), prior), [], [])
  combined = Text.choose(String, List.contains(~String, ~String.eq, names, "*"), "*", String.join(names, ", "))
  Text.Field{"Vary", combined} <> rest

def merge_header(vary: Bool, field: Text.Field, headers: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match vary:
    case False{}: field <> headers
    case True{}:
      Text.Field{_, value} = field
      merged_vary(value, vary_fields(headers))

def response_header(+field: Text.Field, headers: List<&2, Text.Field>) -> List<&2, Text.Field>:
  Text.Field{name, _} = field
  merge_header(String.eq(String.to_lower(name), "vary"), field, headers)

def with_header(field: Text.Field, response: Response) -> Response:
  match response:
    case WithStatus{status, inner}: WithStatus{status, with_header(field, inner)}
    case Page{body, headers, csrf}: Page{body, response_header(field, headers), csrf}
    case Fragment{body, headers, csrf}: Fragment{body, response_header(field, headers), csrf}
    case FrameworkError{error, headers, csrf}: FrameworkError{error, response_header(field, headers), csrf}
    case Raw{Http.Response{status, headers, body}}: raw(Http.Response{status, response_header(field, headers), body})

def response_headers(response: Response) -> List<&2, Text.Field>:
  match response:
    case WithStatus{_, inner}: response_headers(inner)
    case Page{body, headers, csrf}: headers
    case Fragment{body, headers, csrf}: headers
    case FrameworkError{_, headers, _}: headers
    case Raw{Http.Response{status, headers, body}}: headers

def has_session_cookie(response: Response) -> Bool:
  List.any(~&2, ~Text.Field, ~Session.is_session_cookie, response_headers(response))

def with_csrf(token: Maybe<&2, String>, response: Response) -> Response:
  match response:
    case WithStatus{status, inner}: WithStatus{status, with_csrf(token, inner)}
    case Page{body, headers, old}: Page{body, headers, token}
    case Fragment{body, headers, old}: Fragment{body, headers, token}
    case FrameworkError{error, headers, _}: FrameworkError{error, headers, token}
    case Raw{wire}: raw(wire)

def finish_error(layout: Html.Html -> Html.Html, views: ErrorPage.Views, +request_headers: List<&2, Text.Field>,
                 error: ErrorPage.Error, headers: List<&2, Text.Field>, csrf: Maybe<&2, String>) -> Http.Response:
  Http.with_headers(response_header(Text.Field{"Vary", "Accept"}, headers),
    ErrorPage.render(Accept.preferred(request_headers), error, views, request_headers,
      kind => view => Http.html(ErrorPage.status(kind), Html.render(prepare_page(layout, view, csrf)))))

def finish_with_errors(~layout: Html.Html -> Html.Html, +views: ErrorPage.Views, +request_headers: List<&2, Text.Field>, response: Response) -> Http.Response:
  match response:
    case WithStatus{status, inner}: at_status(status, finish_with_errors(~layout, views, request_headers, inner))
    case Page{body, headers, csrf}:
      Http.with_headers(headers, Http.html(200, Html.render(prepare_page(layout, body, csrf))))
    case Fragment{body, headers, csrf}: Http.with_headers(headers, Http.html(200, Html.render(Csrf.protect_page(csrf, body))))
    case FrameworkError{error, headers, csrf}: finish_error(layout, views, request_headers, error, headers, csrf)
    case Raw{wire}: wire

def finish_live_status(layout: Html.Html -> Html.Html, +views: ErrorPage.Views, +request_headers: List<&2, Text.Field>, response: Response, eligible: Bool) -> IO(Http.Response):
  match response:
    case WithStatus{+status, inner}:
      do IO<Http.Response>:
        wire : Http.Response <- finish_live_status(layout, views, request_headers, inner, U32.is_eq(status, 200) && eligible)
        return at_status(status, wire)
    case Page{body, headers, csrf}:
      do IO<Http.Response>:
        wire : Http.Response <- LiveView.render(eligible, False{}, prepare_page(layout, body, csrf))
        return Http.with_headers(headers, wire)
    case Fragment{body, headers, csrf}:
      do IO<Http.Response>:
        wire : Http.Response <- LiveView.render(eligible, True{}, Csrf.protect_page(csrf, body))
        return Http.with_headers(headers, wire)
    case FrameworkError{error, headers, csrf}:
      do IO<Http.Response>:
        return finish_error(layout, views, request_headers, error, headers, csrf)
    case Raw{wire}:
      do IO<Http.Response>:
        return wire

def finish_live_with_layout(layout: Html.Html -> Html.Html, views: ErrorPage.Views, request_headers: List<&2, Text.Field>, response: Response) -> IO(Http.Response):
  finish_live_status(layout, views, request_headers, response, True{})

def style_validation_body(~render_message: String -> Html.Html, response: Response) -> Response:
  match response:
    case WithStatus{status, body}: WithStatus{status, style_validation_body(~render_message, body)}
    case Page{body, headers, csrf}: Page{Html.Fragment{Form.style_errors(~render_message, [body])}, headers, csrf}
    case Fragment{body, headers, csrf}: Fragment{Html.Fragment{Form.style_errors(~render_message, [body])}, headers, csrf}
    case other: other

def style_validation(~render_message: String -> Html.Html, response: Response) -> Response:
  match response:
    case WithStatus{422, body}: WithStatus{422, style_validation_body(~render_message, body)}
    case other: other

def finish_live_with_errors(~layout: Html.Html -> Html.Html, views: ErrorPage.Views, request_headers: List<&2, Text.Field>, response: Response) -> IO(Http.Response):
  finish_live_with_layout(layout, views, request_headers, response)

def finish(~layout: Html.Html -> Html.Html, response: Response) -> Http.Response:
  finish_with_errors(~layout, ErrorPage.defaults(), [], response)

def finish_live(~layout: Html.Html -> Html.Html, response: Response) -> IO(Http.Response):
  finish_live_with_errors(~layout, ErrorPage.defaults(), [], response)

def session_cookie(+session: Session.Session, secure: Bool, +response: Response) -> Response:
  Text.choose(Response, has_session_cookie(response), response,
    with_header(Session.cookie_header(session, secure), with_csrf(Some{Session.csrf_token(session)}, response)))

def in_session(config: Config, +session: Session.Session, next: Context -> IO(Response)) -> IO(Response):
  do IO<Response>:
    +response : Response <- next(Context{config, session})
    return Text.choose(Response, has_session_cookie(response), response,
      with_csrf(Some{Session.csrf_token(session)}, response))

def database(config: Config) -> String:
  Config{db, login_path, secure} = config
  db

def context_database(context: Context) -> String:
  Context{config, session} = context
  database(config)

def signed_in_database(context: SignedIn) -> String:
  SignedIn{db, user, session} = context
  db

def signed_in_user(context: SignedIn) -> Session.UserId:
  SignedIn{db, user, session} = context
  user

def secure_cookies(config: Config) -> Bool:
  Config{db, login_path, secure} = config
  secure

def login_redirect(config: Config) -> Response:
  Config{db, login_path, secure} = config
  raw(Http.redirect(login_path))

def server_error() -> Response:
  FrameworkError{ErrorPage.Internal{}, [], None{}}

def text_result(result: Result<&2, &2, String, String>, response: String -> Response) -> Response:
  match result:
    case Done{value}: response(value)
    case Fail{_}: server_error()

def json(value: Json.Json) -> Response:
  text_result(CheckedJson.render(value), payload => raw(Http.json(200, payload)))

def redirect_to(-A: Data, route: Route.Route<A>, value: A) -> Response:
  text_result(Route.path_to(A, route, value), url => raw(Http.redirect(url)))

def session_created(result: Result<&2, &2, String, Session.Session>, +config: Config, next: Context -> IO(Response)) -> IO(Response):
  match result:
    case Fail{detail}:
      do IO<Response>:
        Log.database_failure(detail, "session.create_failed")
        return server_error()
    case Done{+session}:
      do IO<Response>:
        response : Response <- next(Context{config, session})
        return session_cookie(session, secure_cookies(config), response)

def session_loaded(result: Result<&2, &2, String, Maybe<&2, Session.Session>>, +config: Config, next: Context -> IO(Response)) -> IO(Response):
  match result:
    case Fail{detail}:
      do IO<Response>:
        Log.database_failure(detail, "session.load_failed")
        return server_error()
    case Done{Some{session}}: in_session(config, session, next)
    case Done{None{}}:
      do IO<Response>:
        created : Result<&2, &2, String, Session.Session> <- Session.create(database(config))
        session_created(created, config, next)

def with_session(+config: Config, request: Http.Request, next: Context -> IO(Response)) -> IO(Response):
  do IO<Response>:
    session : Result<&2, &2, String, Maybe<&2, Session.Session>> <- Session.load(database(config), request)
    session_loaded(session, config, next)

def existing_loaded(result: Result<&2, &2, String, Maybe<&2, Session.Session>>, config: Config, missing: Response, next: Context -> IO(Response)) -> IO(Response):
  match result:
    case Fail{detail}:
      do IO<Response>:
        Log.database_failure(detail, "session.load_failed")
        return server_error()
    case Done{None{}}:
      do IO<Response>:
        return missing
    case Done{Some{session}}: in_session(config, session, next)

def existing_session(+config: Config, request: Http.Request, missing: Response, next: Context -> IO(Response)) -> IO(Response):
  do IO<Response>:
    result : Result<&2, &2, String, Maybe<&2, Session.Session>> <- Session.load(database(config), request)
    existing_loaded(result, config, missing, next)

def identified(user: Maybe<&2, Session.UserId>, config: Config, session: Session.Session, next: SignedIn -> IO(Response)) -> IO(Response):
  match user:
    case None{}:
      do IO<Response>:
        return login_redirect(config)
    case Some{id}: next(SignedIn{database(config), id, session})

def require_user(context: Context, next: SignedIn -> IO(Response)) -> IO(Response):
  Context{config, +session} = context
  identified(Session.user_id(session), config, session, next)

def with_user(+config: Config, request: Http.Request, next: SignedIn -> IO(Response)) -> IO(Response):
  existing_session(config, request, login_redirect(config), context => require_user(context, next))

def invalid_csrf() -> Response:
  text(403, "Invalid CSRF token")

def verify_csrf(+context: Context, request: Http.Request, +fields: List<&2, Text.Field>, next: Context -> List<&2, Text.Field> -> IO(Response)) -> IO(Response):
  Context{config, session} = context
  do IO<Response>:
    valid : Bool <- Csrf.validate(session, request, fields)
    Text.choose(IO(Response), valid, next(context, fields), do IO<Response>: return invalid_csrf())

def parsed_form(decoded: Result<&2, &2, String, List<&2, Text.Field>>, config: Config, +request: Http.Request, next: Context -> List<&2, Text.Field> -> IO(Response)) -> IO(Response):
  match decoded:
    case Fail{error}:
      do IO<Response>:
        return text(400, error)
    case Done{fields}:
      existing_session(config, request, invalid_csrf(), context => verify_csrf(context, request, fields, next))

def with_form(config: Config, +request: Http.Request, next: Context -> List<&2, Text.Field> -> IO(Response)) -> IO(Response):
  parsed_form(Form.parse(request), config, request, next)

def signed_in(result: Result<&2, &2, String, Session.Session>, secure: Bool, response: Response) -> Response:
  match result:
    case Fail{_}: server_error()
    case Done{+rotated}:
      with_header(Session.cookie_header(rotated, secure), with_csrf(Some{Session.csrf_token(rotated)}, response))

def sign_in(context: Context, user_id: Session.UserId, response: Response) -> IO(Response):
  Context{+config, session} = context
  do IO<Response>:
    result : Result<&2, &2, String, Session.Session> <- Auth.login(database(config), session, user_id)
    return signed_in(result, secure_cookies(config), response)

def signed_out(result: Result<&2, &2, String, Sql.Rows>, secure: Bool, response: Response) -> Response:
  match result:
    case Fail{_}: server_error()
    case Done{_}: with_header(Session.expired_cookie_header(secure), with_csrf(None{}, response))

def sign_out(context: Context, response: Response) -> IO(Response):
  Context{+config, session} = context
  do IO<Response>:
    result : Result<&2, &2, String, Sql.Rows> <- Session.destroy(database(config), session)
    return signed_out(result, secure_cookies(config), response)
