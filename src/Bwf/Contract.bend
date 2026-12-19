import Base
import ./Form.bend as Form
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/html/Html.bend as Html
import ../../libs/json/Json.bend as Json
import ../../libs/json/CheckedJson.bend as CheckedJson
import ../../libs/openapi/Integer.bend as Integer
import ./Controller.bend as Controller
import ./Cookie.bend as Cookie
import ./Session.bend as Session

# A redirect takes a GET destination. Session changes are applied by the framework.
type Redirect<-D: Data> is Data:
  To{destination: D}
  SignIn{context: Controller.Context, user: Session.UserId, destination: D}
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
  # A boosted link with the default body target needs the whole page.
  +boosted_page = String.eq(Http.request_method(request), "GET") &&
    String.eq(Text.value_or(Http.header(request, "hx-boosted"), ""), "true") &&
    String.is_empty(Text.value_or(Http.header(request, "hx-target"), ""))
  String.eq(Text.value_or(Http.header(request, "hx-request"), ""), "true") &&
    Bool.not(boosted_page || String.eq(Text.value_or(Http.header(request, "hx-history-restore-request"), ""), "true"))

def redirect_location(redirect: Bool, location: Maybe<&2, String>, status: U32, headers: List<&2, Text.Field>, body: String) -> Controller.Response:
  match redirect location:
    case True{} Some{url}: Controller.raw(Http.Response{200, Text.Field{"HX-Location", url} <> headers, ""})
    case _ _: Controller.raw(Http.Response{status, headers, body})

def htmx_redirect(fragment: Bool, response: Controller.Response) -> Controller.Response:
  match response:
    case Controller.Raw{Http.Response{+status, +headers, body}}:
      redirect_location(fragment && U32.is_eq(status, 303), Text.lookup(headers, "Location"), status, headers, body)
    case other: other

def htmx_response(fragment: Bool, action: IO(Controller.Response)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    response : Controller.Response <- action
    return Controller.with_header(Text.Field{"Vary", "HX-Request, HX-History-Restore-Request, HX-Boosted, HX-Target"}, htmx_redirect(fragment, response))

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
  Visitor{config: Controller.Config, user: Maybe<&2, Session.UserId>}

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
  Controller.text_result(CheckedJson.render(payload), text => Controller.raw(Http.json(status, text)))

def negotiated(~H: Type, ~J: Type, format: Representation, status: U32, body: NegotiatedBody(format, H, J),
               html: U32 -> H -> Controller.Response, encode: J -> Json.Json) -> Controller.Response:
  match format:
    case Accept.Html{}: html(status, body)
    case Accept.Json{}: json(status, encode(body))

def json_as(status: U32, media: String, payload: Json.Json) -> Controller.Response:
  Controller.text_result(CheckedJson.render(payload), text => Controller.raw(Http.Response{status, [Text.Field{"Content-Type", media}], text}))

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

# An optional identity still needs CSRF protection when a browser sends
# its session cookie. Anonymous requests without a cookie stay stateless.
def visitor_write(cookie: Maybe<&2,String>, cfg: Controller.Config, request: Http.Request, next: Visitor -> IO(Controller.Response)) -> IO(Controller.Response):
  match cookie:
    case None{}: next(Visitor{cfg, None{}})
    case Some{_}: json_session(cfg, request, context => next(visitor(context)))

def with_visitor_write(cfg: Controller.Config, +request: Http.Request, next: Visitor -> IO(Controller.Response)) -> IO(Controller.Response):
  visitor_write(Cookie.get(request, "bwf_session"), cfg, request, next)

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

def validation_response(+preview: Bool, +fragment: Bool, output: Form.Output) -> Controller.Response:
  match output:
    case Form.ValidationJson{+errors}:
      json(Text.choose(U32,preview,200,422),Json.Obj{[("valid",Json.Boolean{List.is_empty(&2,Json.Json,errors)}),("errors",Json.Arr{errors})]})
    case Form.Markup{+html}:
      Text.choose(Controller.Response,preview || fragment,fragment_at(Text.choose(U32,preview,200,422),html),html_at(422,html))

def decided(~R: Data, decision: Form.Decision<R>, fragment: Bool, encode: R -> IO(Controller.Response)) -> IO(Controller.Response):
  match decision:
    case Form.Completed{result}: encode(result)
    case Form.FeedbackResponse{preview,output}:
      do IO<Controller.Response>:
        return validation_response(preview,fragment,output)

def finish_form(~R: Data, effect: IO(Form.Decision<R>), fragment: Bool, encode: R -> IO(Controller.Response)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    decision : Form.Decision<R> <- effect
    decided(~R,decision,fragment,encode)

def json_selection(fields: List<&2,Sigma<&2,&2,String,_ => Json.Json>>, +scope: Form.Scope) -> Bool:
  match fields:
    case Nil{}: True{}
    case (key,_) <> rest: Form.selected(scope,key) && json_selection(rest,scope)

def json_input(+value: Json.Json, +scope: Form.Scope, +wire: List<&2,Form.Wire>, labels: List<&2,String>, closed: Bool) -> Result<&2,&2,String,Form.SubmissionData>:
  match value:
    case Json.Obj{+items}:
      do Result<&2,&2,String,Form.SubmissionData>:
        _ : Unit <- object_keys(items,[],labels,closed)
        Text.choose(Result<&2,&2,String,Form.SubmissionData>,json_selection(items,scope),
          Done{Form.json_fields(wire,Json.Obj{items})},Fail{"Unexpected form field"})
    case _: Fail{"Expected JSON object"}

def json_format(format: Representation) -> Bool:
  match format:
    case Accept.Json{}: True{}
    case Accept.Html{}: False{}

def submitted(ctx: Controller.Context, data: Form.SubmissionData, scope: Form.Scope,
              next: Controller.Context -> List<&2,Text.Field> -> List<&2,String> -> Form.Scope -> IO(Controller.Response)) -> IO(Controller.Response):
  Form.SubmissionData{fields,invalid} = data
  next(ctx,fields,invalid,scope)

def validation_json(request: Http.Request, scope: Form.Scope, wire: List<&2,Form.Wire>, names: List<&2,String>, closed: Bool) -> Result<&2,&2,String,Form.SubmissionData>:
  do Result<&2,&2,String,Form.SubmissionData>:
    body : Json.Json <- json_body(request)
    json_input(body,scope,wire,names,closed)

def validation_media(use_form: Bool, use_json: Bool, config: Controller.Config, +request: Http.Request,
                     wire: List<&2,Form.Wire>, +names: List<&2,String>, +closed: Bool,
                     next: Controller.Context -> List<&2,Text.Field> -> List<&2,String> -> Form.Scope -> IO(Controller.Response)) -> IO(Controller.Response):
  match use_form use_json:
    case True{} _:
      Controller.with_form(config,request,ctx => +fields =>
        decoded(~Form.Scope,Form.request(Http.request_headers(request),fields,names,closed),400,scope => next(ctx,fields,[],scope)))
    case False{} True{}:
      json_session(config,request,ctx => decoded(~Form.Scope,Form.scope(Http.request_headers(request),names),400,+scope =>
        decoded(~Form.SubmissionData,validation_json(request,scope,wire,names,closed),400,data =>
          submitted(ctx,data,scope,next))))
    case False{} False{}:
      do IO<Controller.Response>:
        return Controller.text(415,"Unsupported media type")

def validation_input(config: Controller.Config, +request: Http.Request, form: Bool, json_enabled: Bool,
                     wire: List<&2,Form.Wire>, +names: List<&2,String>, +closed: Bool,
                     next: Controller.Context -> List<&2,Text.Field> -> List<&2,String> -> Form.Scope -> IO(Controller.Response)) -> IO(Controller.Response):
  +media = String.to_lower(String.trim(Text.value_or(List.head(&2,String,String.split(Text.value_or(Http.header(request,"content-type"),""),';')),"")))
  validation_media(form && String.eq(media,"application/x-www-form-urlencoded"),json_enabled && String.eq(media,"application/json"),
    config,request,wire,names,closed,next)

def public_fields(data: Form.SubmissionData, scope: Form.Scope, next: List<&2,Text.Field> -> List<&2,String> -> Form.Scope -> IO(Controller.Response)) -> IO(Controller.Response):
  Form.SubmissionData{fields,invalid} = data
  next(fields,invalid,scope)

def public_body(+wire: Http.Request, fields: List<&2,Form.Wire>, +labels: List<&2,String>, closed: Bool,
                      next: List<&2,Text.Field> -> List<&2,String> -> Form.Scope -> IO(Controller.Response)) -> IO(Controller.Response):
  decoded(~Form.Scope,Form.scope(Http.request_headers(wire),labels),400,+scope =>
    decoded(~Form.SubmissionData,validation_json(wire,scope,fields,labels,closed),400,data =>
      public_fields(data,scope,next)))

def public_validation(+wire: Http.Request, fields: List<&2,Form.Wire>, labels: List<&2,String>, closed: Bool,
                      next: List<&2,Text.Field> -> List<&2,String> -> Form.Scope -> IO(Controller.Response)) -> IO(Controller.Response):
  +media = Text.value_or(List.head(&2,String,String.split(Text.value_or(Http.header(wire,"content-type"),""),';')),"")
  Text.choose(IO(Controller.Response),String.eq(String.to_lower(String.trim(media)),"application/json"),
    public_body(wire,fields,labels,closed,next),do IO<Controller.Response>: return Controller.text(415,"Unsupported media type"))

def only_json(request: Http.Request, next: Bool -> IO(Controller.Response)) -> IO(Controller.Response):
  +values = Accept.values(Http.request_headers(request))
  +ranges = Accept.ranges(Accept.split(String.join(values,","),','))
  Text.choose(IO(Controller.Response),List.is_empty(&2,String,values) || Accept.positive(Accept.score(ranges,"application/json","application/*",Accept.Score{0,0})),
    next(False{}),do IO<Controller.Response>: return Controller.text(406,"Expected application/json"))
