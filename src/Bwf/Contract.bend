import Base
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/html/Html.bend as Html
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Integer.bend as Integer
import ./Controller.bend as Controller
import ./Cookie.bend as Cookie
import ./Session.bend as Session
import ./RefreshPolicy.bend as Refresh

# A redirect takes a GET destination. Session changes are applied by the framework.
type Redirect<-D: Data> is Data:
  To{destination: D}
  SignIn{context: Controller.Context, user: String, destination: D}
  SignOut{context: Controller.Context, destination: D}

def redirect(~D: Data, ~location: D -> String, value: Redirect<D>) -> IO(Controller.Response):
  match value:
    case To{target}:
      do IO<Controller.Response>:
        return Controller.raw(Http.redirect(location(target)))
    case SignIn{context, user, target}: Controller.sign_in(context, user, Controller.raw(Http.redirect(location(target))))
    case SignOut{context, target}: Controller.sign_out(context, Controller.raw(Http.redirect(location(target))))

def finish(-A: Type, action: IO(A), encode: A -> IO(Controller.Response)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    answer : A <- action
    encode(answer)

def RefreshPolicy() -> Type:
  Refresh.Policy

def without_refresh() -> RefreshPolicy:
  Refresh.Disabled{}

def mark_refresh(page: Bool, response: Controller.Response) -> Controller.Response:
  match page:
    case True{}: Controller.watch_page(response)
    case False{}: response

def cache_refresh(capture: Bool, response: Controller.Response) -> Controller.Response:
  match capture:
    case True{}: Controller.with_header(Text.Field{"X-Bwf-Refresh", "capture"}, response)
    case False{}: response

def refresh_allowed(allowed: Bool, page: Bool, capture: Bool, action: IO(Controller.Response)) -> IO(Controller.Response):
  match allowed page:
    case False{} _:
      do IO<Controller.Response>:
        return Controller.raw(Http.Response{204, [Text.Field{"X-Bwf-Refresh", "skip"}], ""})
    case True{} selected:
      do IO<Controller.Response>:
        original : Controller.Response <- action
        return cache_refresh(capture, mark_refresh(selected, original))

def refresh_method(method: String, changes: String, page: Bool, filters: List<&1, Refresh.Filter>, capture: Bool, action: IO(Controller.Response)) -> IO(Controller.Response):
  match method:
    case "GET": refresh_allowed(Refresh.should_refresh(changes, filters), page, capture, action)
    case _: action

def refresh_with_capture(policy: RefreshPolicy, +request: Http.Request, capture: Bool, action: IO(Controller.Response)) -> IO(Controller.Response):
  match policy:
    case Refresh.Disabled{}: action
    case Refresh.Watch{page, filters}:
      refresh_method(Http.request_method(request), Text.value_or(Http.header(request, "x-bwf-refresh-changes"), "*"), page, filters, capture, action)

def Representation() -> Data:
  Accept.Representation

def representation_response(choice: Maybe<&2, Representation>, next: Representation -> IO(Controller.Response)) -> IO(Controller.Response):
  match choice:
    case Some{representation}: next(representation)
    case None{}:
      do IO<Controller.Response>:
        return Controller.text(406, "Available response types: text/html, application/json")

def with_representation(request: Http.Request, next: Representation -> IO(Controller.Response)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    response : Controller.Response <- representation_response(Accept.preferred(Http.request_headers(request)), next)
    return Controller.with_header(Text.Field{"Vary", "Accept"}, response)

def NegotiatedBody(format: Representation, H: Type, J: Type) -> Type:
  match format:
    case Accept.Html{}: H
    case Accept.Json{}: J

def html_at(status: U32, view: Html.Html) -> Controller.Response:
  Controller.WithStatus{status, Controller.render(view)}

def fragment_at(status: U32, body: Html.Html) -> Controller.Response:
  Controller.WithStatus{status, Controller.render_fragment(body)}

def fragment_requested(+request: Http.Request) -> Bool:
  String.eq(Text.value_or(Http.header(request, "hx-request"), ""), "true") &&
    Bool.not(String.eq(Text.value_or(Http.header(request, "hx-history-restore-request"), ""), "true"))

def redirect_location(redirect: Bool, location: Maybe<&2, String>, status: U32, headers: List<&2, Text.Field>, body: String) -> Controller.Response:
  match redirect location:
    case True{} Some{url}: Controller.raw(Http.Response{200, Text.Field{"HX-Redirect", url} <> headers, ""})
    case _ _: Controller.raw(Http.Response{status, headers, body})

def htmx_redirect(fragment: Bool, response: Controller.Response) -> Controller.Response:
  match response:
    case Controller.Raw{Http.Response{+status, +headers, body}}:
      redirect_location(fragment && U32.is_eq(status, 303), Text.lookup(headers, "Location"), status, headers, body)
    case other: other

def htmx_response(fragment: Bool, action: IO(Controller.Response)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    response : Controller.Response <- action
    return Controller.with_header(Text.Field{"Vary", "HX-Request, HX-History-Restore-Request"}, htmx_redirect(fragment, response))

def html_fragment(format: Representation, request: Http.Request) -> Bool:
  match format:
    case Accept.Html{}: fragment_requested(request)
    case Accept.Json{}: False{}

def negotiated_htmx(format: Representation, request: Http.Request, next: Bool -> IO(Controller.Response)) -> IO(Controller.Response):
  +fragment = html_fragment(format, request)
  htmx_response(fragment, next(fragment))

def decoded(~A: Data, result: Result<&2, &2, String, A>, status: U32, next: A -> IO(Controller.Response)) -> IO(Controller.Response):
  match result:
    case Done{value}: next(value)
    case Fail{reason}:
      do IO<Controller.Response>:
        return Controller.text(status, reason)

type Visitor is Data:
  Visitor{config: Controller.Config, user: Maybe<&2, String>}

def visitor(context: Controller.Context) -> Visitor:
  Controller.Context{config, session} = context
  Visitor{config, Session.user_id(session)}

def visit(cookie: Maybe<&2, String>, cfg: Controller.Config, request: Http.Request, next: Visitor -> IO(Controller.Response)) -> IO(Controller.Response):
  match cookie:
    case None{}: next(Visitor{cfg, None{}})
    case Some{_}: Controller.with_session(cfg, request, context => next(visitor(context)))

def with_visitor(cfg: Controller.Config, +request: Http.Request, next: Visitor -> IO(Controller.Response)) -> IO(Controller.Response):
  visit(Cookie.get(request, "bwf_session"), cfg, request, next)

def json(status: U32, payload: Json.Json) -> Controller.Response:
  Controller.text_result(Json.render(payload), text => Controller.raw(Http.json(status, text)))

def negotiated(~H: Type, ~J: Type, format: Representation, status: U32, body: NegotiatedBody(format, H, J),
               html: U32 -> H -> Controller.Response, encode: J -> Json.Json) -> Controller.Response:
  match format:
    case Accept.Html{}: html(status, body)
    case Accept.Json{}: json(status, encode(body))

def json_as(status: U32, media: String, payload: Json.Json) -> Controller.Response:
  Controller.text_result(Json.render(payload), text => Controller.raw(Http.Response{status, [Text.Field{"Content-Type", media}], text}))

def empty(status: U32) -> Controller.Response:
  Controller.raw(Http.Response{status, [], ""})

def json_items(~A: Data, ~encode: A -> Json.Json, items: List<&2, A>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case x <> rest: encode(x) <> json_items(~A, ~encode, rest)

def optional_field(~A: Data, ~encode: A -> Json.Json, key: String, value: Maybe<&2, A>) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match value:
    case None{}: []
    case Some{x}: [(key, encode(x))]

def json_body_as(+expected: String, +request: Http.Request) -> Result<&2, &2, String, Json.Json>:
  header = Text.value_or(Http.header(request, "content-type"), "")
  media = Text.value_or(List.head(&2, String, String.split(header, ';')), "")
  Text.choose(Result<&2, &2, String, Json.Json>, String.eq(String.to_lower(String.trim(media)), expected),
    Json.parse(Http.request_body(request)), Fail{"Expected " ++ expected})

def json_body(request: Http.Request) -> Result<&2, &2, String, Json.Json>:
  json_body_as("application/json", request)

def json_identity(value: Json.Json) -> Result<&2, &2, String, Json.Json>:
  Done{value}

def json_number(value: Json.Json) -> Result<&2, &2, String, String>:
  match value:
    case Json.Number{n}: Done{n}
    case _: Fail{"Expected JSON number"}

def json_integer(value: Json.Json) -> Result<&2, &2, String, String>:
  match value:
    case Json.Number{n}: Integer.normalize(n)
    case _: Fail{"Expected JSON integer"}

def json_boolean(value: Json.Json) -> Result<&2, &2, String, String>:
  match value:
    case Json.Boolean{True{}}: Done{"true"}
    case Json.Boolean{False{}}: Done{"false"}
    case _: Fail{"Expected JSON boolean"}

def read_items(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, xs: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, A>>:
  match xs:
    case Nil{}: Done{[]}
    case x <> rest:
      do Result<&2, &2, String, List<&2, A>>:
        item : A <- decode(x)
        items : List<&2, A> <- read_items(~A, ~decode, rest)
        return item <> items

def read_array(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, value: Json.Json) -> Result<&2, &2, String, List<&2, A>>:
  match value:
    case Json.Arr{xs}: read_items(~A, ~decode, xs)
    case _: Fail{"Expected JSON array"}

def object_keys(fields: List<&2, Sigma<&2, &2, String, _ => Json.Json>>, +seen: List<&2, String>, +allowed: List<&2, String>, +closed: Bool) -> Result<&2, &2, String, Unit>:
  match fields:
    case Nil{}: Done{Unit{}}
    case (+key, _) <> rest:
      Text.choose(Result<&2, &2, String, Unit>, List.contains(~String, ~String.eq, seen, key) ||
        (closed && Bool.not(List.contains(~String, ~String.eq, allowed, key))),
        Fail{"Unexpected or duplicate JSON property: " ++ key}, object_keys(rest, key <> seen, allowed, closed))

def check_object(value: Json.Json, allowed: List<&2, String>, closed: Bool) -> Result<&2, &2, String, Unit>:
  match value:
    case Json.Obj{fields}: object_keys(fields, [], allowed, closed)
    case _: Fail{"Expected JSON object"}

def required_json(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, name: String, field: Maybe<&2, Json.Json>) -> Result<&2, &2, String, A>:
  match field:
    case None{}: Fail{"Missing JSON property: " ++ name}
    case Some{v}: decode(v)

def optional_json(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, field: Maybe<&2, Json.Json>) -> Result<&2, &2, String, Maybe<&2, A>>:
  match field:
    case None{}: Done{None{}}
    case Some{v}:
      do Result<&2, &2, String, Maybe<&2, A>>:
        x : A <- decode(v)
        return Some{x}

def json_session(config: Controller.Config, +request: Http.Request, next: Controller.Context -> IO(Controller.Response)) -> IO(Controller.Response):
  Controller.existing_session(config, request, Controller.invalid_csrf(), context =>
    Controller.verify_csrf(context, request, [], session => fields => next(session)))

def read_body_as(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, media: String, request: Http.Request) -> Result<&2, &2, String, A>:
  do Result<&2, &2, String, A>:
    value : Json.Json <- json_body_as(media, request)
    decode(value)

def read_optional_body_as(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, media: String, +request: Http.Request) -> Result<&2, &2, String, Maybe<&2, A>>:
  Text.choose(Result<&2, &2, String, Maybe<&2, A>>, String.is_empty(Http.request_body(request)), Done{None{}},
    Result.map(&2, &2, String, A, Maybe<&2, A>, v => Some{v}, read_body_as(~A, ~decode, media, request)))

def read_body(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, request: Http.Request) -> Result<&2, &2, String, A>:
  read_body_as(~A, ~decode, "application/json", request)

def read_optional_body(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, request: Http.Request) -> Result<&2, &2, String, Maybe<&2, A>>:
  read_optional_body_as(~A, ~decode, "application/json", request)

def json_nullable(~A: Data, ~encode: A -> Json.Json, v: Maybe<&2, A>) -> Json.Json:
  match v:
    case None{}: Json.Null{}
    case Some{x}: encode(x)

def read_nullable(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, v: Json.Json) -> Result<&2, &2, String, Maybe<&2, A>>:
  match v:
    case Json.Null{}: Done{None{}}
    case other: optional_json(~A, ~decode, Some{other})

def json_null(v: Unit) -> Json.Json:
  Json.Null{}

def read_null(v: Json.Json) -> Result<&2, &2, String, Unit>:
  match v:
    case Json.Null{}: Done{Unit{}}
    case _: Fail{"Expected JSON null"}

def map_pairs(~A: Data, ~encode: A -> Json.Json, pairs: List<&2, Sigma<&2, &2, String, _ => A>>) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match pairs:
    case Nil{}: []
    case (key, value) <> rest: (key, encode(value)) <> map_pairs(~A, ~encode, rest)

def read_pairs(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, pairs: List<&2, Sigma<&2, &2, String, _ => Json.Json>>) -> Result<&2, &2, String, List<&2, Sigma<&2, &2, String, _ => A>>>:
  match pairs:
    case Nil{}: Done{[]}
    case (key, value) <> rest:
      do Result<&2, &2, String, List<&2, Sigma<&2, &2, String, _ => A>>>:
        x : A <- decode(value)
        xs : List<&2, Sigma<&2, &2, String, _ => A>> <- read_pairs(~A, ~decode, rest)
        return (key, x) <> xs

def read_map(~A: Data, ~decode: Json.Json -> Result<&2, &2, String, A>, v: Json.Json) -> Result<&2, &2, String, List<&2, Sigma<&2, &2, String, _ => A>>>:
  match v:
    case Json.Obj{+pairs}:
      do Result<&2, &2, String, List<&2, Sigma<&2, &2, String, _ => A>>>:
        checked : Unit <- object_keys(pairs, [], [], False{})
        read_pairs(~A, ~decode, pairs)
    case _: Fail{"Expected JSON object"}

def optional_header(~A: Data, ~show: A -> String, name: String, value: Maybe<&2, A>, response: Controller.Response) -> Controller.Response:
  match value:
    case None{}: response
    case Some{x}: Controller.with_header(Text.Field{name, show(x)}, response)

def distinct_keys(~A: Data, ~key: A -> String, xs: List<&2, A>, +seen: List<&2, String>) -> Bool:
  match xs:
    case Nil{}: True{}
    case x <> rest:
      +k = key(x)
      Bool.not(List.contains(~String, ~String.eq, seen, k)) && distinct_keys(~A, ~key, rest, k <> seen)

def integer_key(s: String) -> String:
  match s:
    case "-0": "0"
    case other: other

def fresh_keys(~A: Data, fields: List<&2, Sigma<&2, &2, String, _ => A>>, +used: List<&2, String>) -> Bool:
  match fields:
    case Nil{}: True{}
    case (+key, _) <> rest:
      Bool.not(List.contains(~String, ~String.eq, used, key)) && fresh_keys(~A, rest, key <> used)

def extra_pairs(fields: List<&2, Sigma<&2, &2, String, _ => Json.Json>>, +known: List<&2, String>) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match fields:
    case Nil{}: []
    case (+key, v) <> rest:
      +tail = extra_pairs(rest, known)
      Text.choose(List<&2, Sigma<&2, &2, String, _ => Json.Json>>, List.contains(~String, ~String.eq, known, key), tail, (key, v) <> tail)

def read_extras(~A: Data, ~read: Json.Json -> Result<&2, &2, String, A>, value: Json.Json, known: List<&2, String>) -> Result<&2, &2, String, List<&2, Sigma<&2, &2, String, _ => A>>>:
  match value:
    case Json.Obj{fields}: read_pairs(~A, ~read, extra_pairs(fields, known))
    case _: Fail{"Expected JSON object"}
