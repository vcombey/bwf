import Base
import ../OpenApiCode/Access.bend as Access
import ./FormMode.bend as FormMode
import ./Session.bend as S
import ./Types.bend as Types
import ./Parameters.bend as P
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonEqual.bend as Equal
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def json_token(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{+c,rest}: (Char.is_alpha(c) || Char.is_digit(c) || String.contains("!#$%&^_.+-",Char.show(c))) && json_token(rest)

def json_media(media: String) -> Bool:
  +key = String.to_lower(media)
  +sub = String.drop(key,12n)
  String.eq(key,"application/json") || String.starts_with(key,"application/") && String.ends_with(sub,"+json") &&
    Nat.is_gt(String.length(sub),5n) && json_token(String.take(sub,Nat.sub(String.length(sub),5n)))

def status(code: String) -> Bool:
  match code:
    case "default": True{}
    case SCon{+n,SCon{+a,SCon{+b,SNil{}}}}: String.contains("12345",Char.show(n)) &&
      ((Char.is_digit(a) && Char.is_digit(b)) || (Char.is_eq(a,'X') && Char.is_eq(b,'X')))
    case _: False{}

def statuses(xs: List<&2,String>) -> Bool:
  match xs:
    case Nil{}: True{}
    case x <> rest: status(x) && statuses(rest)

def json_request(media: Doc.Fields, +op: String, access: Access.Mode, required: Bool) -> S.Job<Json.Json>:
  match media:
    case (+key,item) <> Nil{}:
      do S.Job<Json.Json>:
        S.require(json_media(key) && Bool.not(Access.visitor(access)),op ++ ": unsupported request media type or access policy")
        +resolved : Json.Json <- Types.node(Maybe.default(&2,Json.Json,Json.field(item,"schema"),S.empty()),Names.first_upper(op) ++ "Input",[])
        Types.include_reader(Doc.text(S.at(resolved,0n)))
        +codec : Json.Json = S.at(resolved,1n)
        return Json.Arr{[S.at(codec,0n),S.at(codec,2n),Json.Str{String.to_lower(key)},Json.Boolean{required}]}
    case _: S.fail(Json.Json,op ++ ": supply one request media type")

def request_body(form: P.Form, +body: Json.Json, +op: String, +access: Access.Mode, detailed: Bool, live: Bool) -> S.Job<Json.Json>:
  P.Form{+params,_,+component} = form
  +content = S.fields(Doc.get(body,"content"))
  Lex.select(S.Job<Json.Json>,Doc.exists(body),_ =>
    do S.Job<Json.Json>:
      S.require(Nat.is_eq(List.length(&2,Sigma<&2,&2,String,_ => Json.Json>,content),1n) ||
        (live && Nat.is_eq(List.length(&2,Sigma<&2,&2,String,_ => Json.Json>,content),2n) && Doc.exists(Doc.get(Json.Obj{content},"application/json")) &&
          Doc.exists(Doc.get(Json.Obj{content},"application/x-www-form-urlencoded"))),op ++ ": supply one request media type")
      Lex.select(S.Job<Json.Json>,Doc.exists(params),_ => S.Job.pure(Json.Json,Json.Arr{[Json.Str{Text.choose(String,String.is_empty(component),Names.first_upper(op) ++ "Body",component)},
        Json.Boolean{Bool.not(List.is_empty(&2,Json.Json,Doc.items(params)))}, Json.Boolean{detailed}]}),_ => json_request(content,op,access,Doc.truth(Doc.get(body,"required")))),
    _ => S.Job.pure(Json.Json,Json.Null{}))

def header(+tag: String, +name: String, raw: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    +spec : Json.Json <- P.resolved(raw)
    S.require(P.header(name) && Bool.not(S.contains(["connection","transfer-encoding","content-length","trailer","upgrade"],String.to_lower(name))) &&
      String.eq(P.default_string(spec,"style","simple"),"simple") && Bool.not(Doc.exists(Doc.get(spec,"content"))) && Doc.exists(Doc.get(spec,"schema")),
      tag ++ ": unsupported response header " ++ name)
    codec : Json.Json <- Types.scalar(Doc.get(spec,"schema"),tag ++ "Headers" ++ Names.type_name(name),False{},True{})
    return P.description(name,codec,Doc.truth(Doc.get(spec,"required")),False{},False{})

type Headers is Data:
  Headers{items: List<&2,Json.Json>, redirect: Bool}

def headers(xs: Doc.Fields, +tag: String, +op: String, +found: List<&2,String>, +see_other: Bool, +redirect: Bool, +items: List<&2,Json.Json>) -> S.Job<Headers>:
  match xs:
    case Nil{}: S.Job.pure(Headers,Headers{List.reverse(&2,Json.Json,items),redirect})
    case (+name,raw) <> +tail:
      +key = String.to_lower(name)
      Lex.select(S.Job<Headers>,String.eq(key,"content-type"),_ => headers(tail,tag,op,found,see_other,redirect,items),_ =>
        do S.Job<Headers>:
          S.require(Bool.not(S.contains(found,key)),op ++ ": duplicate response header")
          Lex.select(S.Job<Headers>,see_other && String.eq(key,"location"),_ => headers(tail,tag,op,key <> found,see_other,True{},items),_ =>
            do S.Job<Headers>:
              value : Json.Json <- header(tag,name,raw)
              headers(tail,tag,op,key <> found,see_other,redirect,value <> items)))

def definition(value: Json.Json, label: String) -> S.Job<Unit>:
  match value:
    case Json.Arr{Json.Str{name} <> code <> Nil{}}: Types.register("replyDefinitions",name,code,"Conflicting " ++ label ++ " ")
    case _: S.Job.pure(Unit,Unit{})

def media_value(+key: String, +item: Json.Json, op: String, tag: String) -> S.Job<Json.Json>:
  Lex.select(S.Job<Json.Json>,json_media(key),_ =>
    do S.Job<Json.Json>:
      value : Json.Json <- Types.node(Maybe.default(&2,Json.Json,Json.field(item,"schema"),S.empty()),tag ++ "Payload",[])
      +codec : Json.Json = S.at(value,1n)
      return Json.Arr{[Json.Str{key},S.at(codec,0n),S.at(codec,1n)]},_ =>
    do S.Job<Json.Json>:
      +msg : String = op ++ ": unsupported response media or schema '" ++ key ++ "'"
      S.require(S.contains(["text/html","text/plain"],key),msg)
      schema : Json.Json <- S.resolve("schema",Doc.get(item,"schema"))
      S.require(Equal.equal(S.at(schema,1n),Json.Obj{[("type",Json.Str{"string"})]}),msg)
      return Json.Arr{[Json.Str{key},Json.Str{""},Json.Str{""}]})

def html_json(html: Json.Json, json: Json.Json, +op: String, +tag: String, redirect: Bool) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    S.require(Bool.not(redirect),op ++ ": unsupported response content alternatives")
    _ : Json.Json <- media_value("text/html",html,op,tag)
    +payload : Json.Json <- media_value("application/json",json,op,tag)
    return Json.Arr{[Json.Str{"html-json"},S.at(payload,1n),S.at(payload,2n)]}

def media_fields(xs: Doc.Fields, +op: String, tag: String, redirect: Bool) -> S.Job<Json.Json>:
  match xs:
    case Nil{}: S.Job.pure(Json.Json,Json.Arr{[Json.Str{Text.choose(String,redirect,"redirect","")},Json.Str{""},Json.Str{""}]})
    case (key,item) <> Nil{}:
      do S.Job<Json.Json>:
        S.require(Bool.not(redirect),op ++ ": unsupported response content alternatives")
        media_value(key,item,op,tag)
    case ("text/html",html) <> ("application/json",json) <> Nil{}: html_json(html,json,op,tag,redirect)
    case ("application/json",json) <> ("text/html",html) <> Nil{}: html_json(html,json,op,tag,redirect)
    case _: S.fail(Json.Json,op ++ ": unsupported response content alternatives")

# Standard failures negotiate independently of the successful representation.
# Check the wire contract before delegating the body to ErrorPage.render.
def error_content() -> Json.Json:
  +text : Json.Json = Json.Obj{[("type",Json.Str{"string"})]}
  +plain : Json.Json = Json.Obj{[("schema",text)]}
  fields : Json.Json = Json.Obj{[("statusCode",Json.Obj{[("type",Json.Str{"integer"})]}),("message",text)]}
  schema : Json.Json = Json.Obj{[("type",Json.Str{"object"}),("required",Json.Arr{[Json.Str{"statusCode"},Json.Str{"message"}]}),("properties",fields)]}
  Json.Obj{[("text/html",plain),("application/json",Json.Obj{[("schema",schema)]}),("text/plain",plain)]}

def response_option(option: Json.Json, content: Json.Json, code: String, +op: String, tag: String, redirect: Bool, headers: Bool) -> S.Job<Json.Json>:
  match option:
    case Json.Boolean{True{}}:
      do S.Job<Json.Json>:
        S.require(S.contains(["404","500"],code) && Bool.not(headers),
          op ++ ": x-bwf-error-page requires a 404 or 500 without response headers")
        S.require(Equal.equal(content,error_content()),
          op ++ ": x-bwf-error-page requires text/html, text/plain and application/json with statusCode (integer) and message (string)")
        return Json.Arr{[Json.Str{"error-page"},Json.Str{""},Json.Str{""}]}
    case Json.Null{}: media_fields(S.fields(content),op,tag,redirect)
    case Json.Boolean{False{}}: media_fields(S.fields(content),op,tag,redirect)
    case _: S.fail(Json.Json,op ++ ": x-bwf-error-page must be a boolean")

def response_media(+resp: Json.Json, code: String, +op: String, tag: String, redirect: Bool) -> S.Job<Json.Json>:
  +content = Doc.get(resp,"content")
  response_option(Doc.get(resp,"x-bwf-error-page"),content,code,op,tag,redirect,Doc.exists(Doc.get(resp,"headers")))

def location(xs: Doc.Fields) -> Bool:
  match xs:
    case Nil{}: False{}
    case (key,_) <> rest: String.eq(String.to_lower(key),"location") || location(rest)

def variant(header: Headers, tag: String, code: String, covered: Json.Json, media: Json.Json) -> S.Job<List<&2,Json.Json>>:
  Headers{fields,_} = header
  do S.Job<List<&2,Json.Json>>:
    +value : Json.Json <- S.emit("response",Json.Str{tag} <> Json.Str{code} <> covered <> Json.Arr{fields} <> Doc.items(media))
    definition(S.at(value,0n),"status coverage for")
    definition(S.at(value,1n),"response headers")
    return Doc.items(S.at(value,2n))

def headers_for(fields: Doc.Fields, tag: String, op: String, see_other: Bool) -> S.Job<Headers>:
  headers(fields,tag,op,[],see_other,False{},[])

def negotiated(rows: List<&2, Json.Json>) -> Bool:
  match rows:
    case Nil{}: False{}
    case row <> tail: Doc.truth(S.at(row,2n)) || negotiated(tail)

def indexed(rows: List<&2, Json.Json>) -> Bool:
  match rows:
    case Nil{}: False{}
    case +row <> tail: Doc.truth(S.at(row,2n)) || Doc.truth(S.at(row,5n)) || indexed(tail)

# Infer status-specific constructors only when both formats are available.
# A live 200 is validation feedback, independent of the final result.
def success_format(content: Doc.Fields, code: String, redirect: Bool) -> String:
  match content:
    case ("text/html", _) <> Nil{}: "html"
    case (media, _) <> Nil{}: Text.choose(String,json_media(media),"json","")
    case Nil{}: Text.choose(String,redirect && String.eq(code,"204"),"json","")
    case _: ""

def success_formats(items: Doc.Fields, +doc: Json.Json, +live: Bool, +redirect: Bool) -> Doc.Fields:
  match items:
    case Nil{}: []
    case (+code,raw) <> rest:
      +tail = success_formats(rest,doc,live,redirect)
      Lex.select(Doc.Fields,String.starts_with(code,"2") && Bool.not(live && String.eq(code,"200")),_ =>
        +content = S.fields(Doc.get(FormMode.resolved(raw,doc),"content"))
        +format = success_format(content,code,redirect)
        Text.choose(Doc.Fields,String.is_empty(format),tail,(code,Json.Str{format}) <> tail),_ => tail)

def includes_format(items: Doc.Fields, +format: String) -> Bool:
  match items:
    case Nil{}: False{}
    case (_,value) <> rest: String.eq(Doc.text(value),format) || includes_format(rest,format)

def formats(+responses: Json.Json, +doc: Json.Json, live: Bool) -> Json.Json:
  +other = FormMode.resolved(Doc.get(responses,"303"),doc)
  +redirect = location(S.fields(Doc.get(other,"headers"))) && List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,S.fields(Doc.get(other,"content")))
  +success = success_formats(S.fields(responses),doc,live,redirect)
  +choices = Text.choose(Doc.Fields,redirect,("303",Json.Str{"html"}) <> success,success)
  Text.choose(Json.Json,includes_format(choices,"html") && includes_format(choices,"json"),Json.Obj{choices},Json.Null{})

type Variants is Data:
  Variants{html: Bool, rows: List<&2, Json.Json>}

def prepend(kind: String, items: List<&2, Json.Json>, tail: Variants) -> Variants:
  Variants{html, rows} = tail
  Variants{S.contains(["text/html", "html-json"], kind) || html, List.append(&2, Json.Json, items, rows)}

def has_html(items: Variants) -> Bool:
  Variants{html, _} = items
  html

def rows_of(items: Variants) -> List<&2, Json.Json>:
  Variants{_, rows} = items
  rows

def variants(xs: List<&2,String>, +formats: Json.Json, +responses: Json.Json, +covered: Json.Json, +family: String, +op: String, +live: Bool) -> S.Job<Variants>:
  match xs:
    case Nil{}: S.Job.pure(Variants,Variants{False{},[]})
    case +code <> rest:
      +tag = family ++ Text.choose(String,String.eq(code,"default"),"Default",code)
      do S.Job<Variants>:
        +resp : Json.Json <- P.resolved(Doc.get(responses,code))
        +headers : Doc.Fields = S.fields(Doc.get(resp,"headers"))
        +see_other : Bool = String.eq(code,"303")
        +media : Json.Json <- response_media(resp,code,op,tag,see_other && location(headers))
        +fields : Headers <- headers_for(headers,tag,op,see_other)
        +only : String = Doc.text(Doc.get(formats,code))
        +kind : String = Doc.text(S.at(media,0n))
        choices : List<&2,Json.Json> <- Lex.select(S.Job<List<&2,Json.Json>>,live && String.eq(Doc.text(S.at(media,0n)),"html-json") && S.contains(["200","422"],code),_ =>
          do S.Job<List<&2,Json.Json>>:
            page : List<&2,Json.Json> <- variant(fields,tag,code,covered,Json.Arr{[Json.Str{"text/html"},Json.Str{""},Json.Str{""}]})
            api : List<&2,Json.Json> <- variant(fields,tag ++ "Json",code,covered,Json.Arr{[Json.Str{"application/json"},S.at(media,1n),S.at(media,2n)]})
            return List.append(&2,Json.Json,page,api),_ =>
          variant(fields,tag,code,covered,Json.Arr{List.append(&2,Json.Json,Doc.items(media),[Json.Str{only}])}))
        tail : Variants <- variants(rest,formats,responses,covered,family,op,live)
        return prepend(kind, choices, tail)

def same_flag(a: Bool, +b: Bool) -> Bool:
  Text.choose(Bool,a,b,Bool.not(b))

def add(+op: String, +spec: Json.Json, +form: P.Form, +request: Json.Json, +live: Bool, +submission: Bool, format: Bool, +access: Access.Mode) -> S.Job<List<&2,Json.Json>>:
  P.Form{params,_,_} = form
  +is_form = Doc.exists(params)
  +input = Doc.get(request,"content")
  +url = Doc.exists(Doc.get(input,"application/x-www-form-urlencoded"))
  +family = Names.first_upper(op)
  +responses = Doc.get(spec,"responses")
  +codes = List.sort(~String,~String.is_le,S.keys(S.fields(responses)))
  do S.Job<List<&2,Json.Json>>:
    S.require(Bool.not(Maybe.is_some(&2,Json.Json,Json.field(spec,"x-bwf-response-type"))),op ++ ": x-bwf-response-type was removed. Use " ++ family ++ "Response derived from operationId")
    prior : Json.Json <- S.lookup("families",family)
    S.require(Bool.not(Doc.exists(prior)),op ++ ": duplicate generated response type " ++ family ++ "Response")
    S.require(Bool.not(is_form) || Access.session(access) || (live && Bool.not(url || Access.visitor(access))),op ++ ": incompatible form security " ++ Access.context(access))
    S.require(Bool.not(submission) || (url && Bool.not(live) && Bool.not(List.is_empty(&2,Json.Json,Doc.items(params)))),
      op ++ ": Form.Submission requires a URL-encoded form with fields and no live validation")
    +body : Json.Json <- request_body(form,request,op,access,submission,live)
    S.require(statuses(codes),op ++ ": unsupported HTTP response keys")
    S.require(Bool.not(List.is_empty(&2,String,codes)),op ++ ": responses cannot be empty")
    +doc : Json.Json <- S.table("form-document")
    bindings : Json.Json = formats(responses,doc,live)
    +items : Variants <- variants(codes,bindings,responses,Json.Arr{Doc.map2(~String,~Json.Json,~P.str,codes)},family,op,live)
    +choices : List<&2, Json.Json> = rows_of(items)
    +renders_html : Bool = has_html(items)
    controls : Json.Json <- S.table("form-controls " ++ op)
    +entity : Json.Json <- Lex.select(S.Job<Json.Json>,live,_ =>
      do S.Job<Json.Json>:
        +ok : Json.Json <- P.resolved(Doc.get(responses,"200"))
        +error : Json.Json <- P.resolved(Doc.get(responses,"422"))
        +html : Bool = Doc.exists(Doc.get(Doc.get(ok,"content"),"text/html"))
        +json : Bool = Doc.exists(Doc.get(Doc.get(ok,"content"),"application/json"))
        S.require((Bool.not(indexed(choices)) || (html && json)) && Bool.not(negotiated(choices)) && FormMode.feedback(ok,doc,False{}) && FormMode.feedback(error,doc,True{}) &&
          same_flag(html,Doc.exists(Doc.get(Doc.get(error,"content"),"text/html"))) &&
          same_flag(json,Doc.exists(Doc.get(Doc.get(error,"content"),"application/json"))),
          op ++ ": validation requires matching 200 and 422 HTML or JSON validation responses")
        return Json.Obj{[("live",controls),("arrayErrors",Json.Boolean{FormMode.array_errors(error,doc)}),("body",body),("json",Json.Boolean{json}),("html",Json.Boolean{html}),
          ("form",Json.Boolean{url}),("jsonBody",Json.Boolean{Doc.exists(Doc.get(input,"application/json"))})]},
      _ => S.Job.pure(Json.Json,body))
    S.save("families",family,Json.Arr{Json.Boolean{renders_html} <> choices})
    # A redirect and a 204 can depend on Accept without a format-dependent body.
    +indexed : Bool = indexed(choices)
    return [Json.Str{family ++ "Response"},Json.Str{Access.name(access)},Json.Boolean{renders_html},entity,Json.Boolean{indexed},Json.Boolean{indexed || format}]
