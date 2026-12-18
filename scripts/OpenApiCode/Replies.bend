import Base
import ./Parameters.bend as P
import ./Schema.bend as Schema
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def entry(name: String, code: String) -> Json.Json:
  Json.Arr{[Json.Str{name}, Json.Str{code}]}

def exclusions(codes: List<&2, String>, +group: String, +fallback: Bool) -> String:
  match codes:
    case Nil{}: ""
    case +key <> tail:
      +suffix = exclusions(tail, group, fallback)
      Lex.select(String, String.eq(key,"default") || (Bool.not(fallback) && Bool.not(String.starts_with(key, group))), _ => suffix, _ =>
        Lex.select(String, String.ends_with(key,"XX"), _ =>
          Text.choose(String, fallback, " && Bool.not(U32.is_eq(U32.div(s, 100), " ++ String.take(key,1n) ++ "))" ++ suffix, suffix), _ =>
          " && Bool.not(U32.is_eq(s, " ++ key ++ "))" ++ suffix))

def status(+name: String, +key: String, codes: List<&2, String>) -> Json.Json:
  +fallback = String.eq(key,"default")
  +group = String.take(key,1n)
  low = Text.choose(String, fallback, "100", group ++ "00")
  high = Text.choose(String, fallback, "599", group ++ "99")
  checks = "U32.is_ge(s, " ++ low ++ ") && U32.is_le(s, " ++ high ++ ")" ++ exclusions(codes,group,fallback)
  entry(name, Schema.refinement(name, "U32", "s", checks, "Invalid " ++ name, "value") ++
    "\n\ndef http_" ++ name ++ "(status: " ++ name ++ ") -> U32:\n  " ++ name ++ "{s, _} = status\n  s")

type HeaderCode is Data:
  HeaderCode{bindings: List<&2, String>, steps: List<&2, String>, last: String}

def apply_header(tail: HeaderCode, var: String, line: String) -> HeaderCode:
  HeaderCode{vars, lines, last} = tail
  HeaderCode{var <> vars, line <> lines, last}

def header_calls(xs: List<&2, P.Parameter>, +i: Nat, +previous: String) -> HeaderCode:
  match xs:
    case Nil{}: HeaderCode{[], [], previous}
    case P.Parameter{wire, _, kind, +show, _, required, _, _} <> rest:
      +label = Json.quote(wire)
      +var = "v" ++ Nat.show(i)
      +next = "r" ++ Nat.show(i)
      expression = Text.choose(String, required,
        "Controller.with_header(Text.Field{" ++ label ++ ", " ++ show ++ "(" ++ var ++ ")}, " ++ previous ++ ")",
        "Contract.optional_header(~" ++ kind ++ ", ~" ++ show ++ ", " ++ label ++ ", " ++ var ++ ", " ++ previous ++ ")")
      apply_header(header_calls(rest,Nat.add(i,1n),next), var, "  " ++ next ++ " = " ++ expression)

def header_body(code: HeaderCode, +name: String, fields: List<&2, String>) -> Json.Json:
  HeaderCode{vars, calls, last} = code
  entry(name, "type " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ String.join(fields,", ") ++ "}\n\ndef with_" ++ name ++
    "(headers: " ++ name ++ ", response: Controller.Response) -> Controller.Response:\n  " ++ name ++ "{" ++ String.join(vars,", ") ++
    "} = headers\n" ++ String.join(calls,"\n") ++ "\n  " ++ last)

type Body is Data:
  Body{field: String, args: String, expression: String}

def body(+media: String, +code: String, typ: String, encoder: String) -> Body:
  match media:
    case "error-page":
      kind = Text.choose(String,String.eq(code,"404"),"NotFound","Internal")
      Body{"","","Controller.FrameworkError{ErrorPage." ++ kind ++ "{}, [], None{}}"}
    case "redirect": Body{"target: Contract.Redirect<Destination>", "v", "Contract.redirect(~Destination, ~location, v)"}
    case "": Body{"", "", "Contract.empty(" ++ code ++ ")"}
    case "text/html":
      +render : String = "Controller.render(body)"
      Body{"body: Html.Html","body", Text.choose(String,String.eq(code,"200"),render,"Controller.WithStatus{" ++ code ++ ", " ++ render ++ "}")}
    case "text/plain": Body{"text: String","v","Controller.text(" ++ code ++ ", v)"}
    case _:
      fn = Text.choose(String, String.eq(String.to_lower(media),"application/json"), "Contract.json(" ++ code,
        "Contract.json_as(" ++ code ++ ", " ++ Json.quote(media))
      Body{"value: " ++ typ, "v", fn ++ ", (" ++ encoder ++ ")(v))"}

def pure_response(expr: String) -> String:
  "do IO<Controller.Response>: return " ++ expr

def with_headers(+expr: String, +name: String, redirect: Bool) -> String:
  match redirect:
    case True{}: "IO.bind(Controller.Response, Controller.Response, " ++ expr ++ ", r => " ++ pure_response("with_" ++ name ++ "(headers, r)") ++ ")"
    case False{}: pure_response("with_" ++ name ++ "(headers, " ++ expr ++ ")")

def join(a: String, b: String) -> String:
  match a b:
    case "" _: b
    case _ "": a
    case _ _: a ++ ", " ++ b

def variant(body: Body, +tag: String, +status: String, +headers: String, +redirect: Bool) -> Json.Json:
  Body{fields, args, +result} = body
  prefix = Text.choose(String, String.is_empty(status), "", "status: " ++ status)
  suffix = Text.choose(String, String.is_empty(headers), "", "headers: " ++ headers)
  bindings = join(join(Text.choose(String, String.is_empty(status), "", "status"), args), Text.choose(String, String.is_empty(headers), "", "headers"))
  expr = Lex.select(String, String.is_empty(headers), _ => Text.choose(String, redirect, result, pure_response(result)), _ => with_headers(result, headers, redirect))
  entry("  " ++ tag ++ "{" ++ join(join(prefix, fields),suffix) ++ "}", "    case " ++ tag ++ "{" ++ bindings ++ "}: " ++ expr)

# The proof is erased. A constructor for the other representation
# requires Empty and is therefore unavailable to a checked action.
def guarded(payload: Body, tag: String, status: String, headers: String, redirect: Bool, +only: String) -> Json.Json:
  Body{fields, args, result} = payload
  +test : String = "Contract.json_format(representation)"
  predicate = Text.choose(String, String.eq(only,"json"), test, "Bool.not(" ++ test ++ ")")
  extra = "-allowed: Url.Proof(" ++ predicate ++ ")"
  item = variant(Body{join(fields,extra),join(args,"_"),result},tag,status,headers,redirect)
  Json.Arr{List.append(&2,Json.Json,Doc.items(item),[Json.Boolean{False{}},Json.Null{},Json.Null{},Json.Boolean{True{}}])}

def permitted(+payload: Body, +tag: String, +status: String, +headers: String, +redirect: Bool, +only: String) -> Json.Json:
  Lex.select(Json.Json, String.is_empty(only), _ => variant(payload,tag,status,headers,redirect),
    _ => guarded(payload,tag,status,headers,redirect,only))

def html_variants(only: String, enabled: Bool, tag: String, status: String, headers: String, +code: String, page: Json.Json) -> List<&2, Json.Json>:
  match enabled:
    case False{}: [page]
    case True{}:
      render : String = Text.choose(String, String.eq(code,"200"), "Controller.render_fragment(body)",
        "Controller.WithStatus{" ++ code ++ ", Controller.render_fragment(body)}")
      [permitted(Body{"body: Html.Html","body",render},tag ++ "Fragment",status,headers,False{},only), page]

def negotiated_variant(tag: String, status: String, headers: String, +code: String, +typ: String, encoder: String, +fragment: Bool) -> Json.Json:
  render = Text.choose(String,fragment,"Contract.fragment_at","Contract.html_at")
  expr = "Contract.negotiated(~Html.Html, ~" ++ typ ++ ", representation, " ++ code ++ ", body, " ++ render ++ ", " ++ encoder ++ ")"
  field = "body: Contract.NegotiatedBody(representation, Html.Html, " ++ typ ++ ")"
  Json.Arr{List.append(&2,Json.Json,Doc.items(variant(Body{field,"body",expr},tag,status,headers,False{})),[Json.Boolean{True{}}, Json.Str{code}, Json.Str{""}])}

def default_body(media: String, tag: String, body: String) -> String:
  match media:
    case "text/plain": tag ++ "{ErrorPage.message(" ++ body ++ ")}"
    case "text/html": tag ++ "Page{}"
    case "error-page": tag ++ "{}"
    case "": tag ++ "{}"
    case _: ""

def default_error(tag: String, +code: String, media: String, header: String, +row: Json.Json) -> Json.Json:
  standard = String.eq(code, "404") || String.eq(code, "500")
  body = Text.choose(String, String.eq(code, "404"), "ErrorPage.NotFound{}", "ErrorPage.Internal{}")
  # Keep a declared error with no default distinct from an undeclared status.
  value = Text.choose(String, String.is_empty(header), default_body(media, tag, body), "")
  Text.choose(Json.Json, standard,
    Json.Arr{List.append(&2, Json.Json, Doc.items(row), [Json.Boolean{False{}}, Json.Str{code}, Json.Str{value}])}, row)

def error_page(+tag: String, +code: String, header: String, +media: String, +typ: String, encoder: String, +rows: List<&2, Json.Json>) -> List<&2, Json.Json>:
  +kind = Text.choose(String, String.eq(code, "404"), "NotFound", "Internal")
  +view = "Controller.WithStatus{" ++ code ++ ", Controller.FrameworkError{ErrorPage." ++ kind ++ "{}, [], None{}}}"
  +mixed = String.eq(media, "html-json")
  +payload = Lex.select(Body, mixed, _ =>
    Body{"body: Contract.NegotiatedBody(representation, Unit, " ++ typ ++ ")", "body",
         "Contract.negotiated(~Unit, ~" ++ typ ++ ", representation, " ++ code ++ ", body, _ => _ => " ++ view ++ ", " ++ encoder ++ ")"},
    _ => Body{"", "", view})
  item = variant(payload, tag ++ "Page", "", header, False{})
  Text.choose(List<&2, Json.Json>, (mixed || String.eq(media, "text/html")) && (String.eq(code, "404") || String.eq(code, "500")), item <> rows, rows)

def response_variants(+only: String, +tag: String, +sn: String, +hn: String, +code: String, +media: String, +typ: String, +encoder: String, htmx: Bool) -> List<&2, Json.Json>:
  match media:
    case "html-json":
      +page = negotiated_variant(tag,sn,hn,code,typ,encoder,False{})
      variants = Lex.select(List<&2, Json.Json>,htmx,_ => [negotiated_variant(tag ++ "Fragment",sn,hn,code,typ,encoder,True{}),page],_ => [page])
      error_page(tag,code,hn,"html-json",typ,encoder,variants)
    case +other:
      page = default_error(tag,code,other,hn,permitted(body(other,code,typ,encoder),tag,sn,hn,String.eq(other,"redirect"),only))
      error_page(tag, code, hn, other, typ, encoder, html_variants(only,htmx && String.eq(other,"text/html"),tag,sn,hn,code,page))

def output(only: String, +tag: String, +key: String, codes: List<&2, String>, +headers: List<&2, P.Parameter>, +media: String, typ: String, encoder: String, htmx: Bool) -> Json.Json:
  +dynamic = String.eq(key,"default") || String.ends_with(key,"XX")
  +has_headers = Bool.not(List.is_empty(&2, P.Parameter, headers))
  +sn = Text.choose(String,dynamic,tag ++ "Status","")
  +hn = Text.choose(String,has_headers,tag ++ "Headers","")
  +code = Text.choose(String,dynamic,"http_" ++ sn ++ "(status)",key)
  Json.Arr{[Lex.select(Json.Json,dynamic,_ => status(sn,key,codes),_ => Json.Null{}),
    Lex.select(Json.Json,has_headers,_ => header_body(header_calls(headers,0n,"response"),hn,P.fields(headers)),_ => Json.Null{}),
    Json.Arr{response_variants(only,tag,sn,hn,code,media,typ,encoder,htmx)}]}

def build(args: List<&2, Json.Json>) -> Result<&2, &2, String, Json.Json>:
  match args:
    case Json.Str{tag} <> Json.Str{key} <> Json.Arr{codes} <> Json.Arr{params} <> Json.Boolean{htmx} <> Json.Str{media} <> Json.Str{typ} <> Json.Str{encoder} <> extra:
      do Result<&2, &2, String, Json.Json>:
        headers : List<&2, P.Parameter> <- P.all(params)
        return output(Doc.text(Maybe.default(&2, Json.Json, List.head(&2,Json.Json,extra), Json.Null{})),tag,key,Doc.strings(codes),headers,media,typ,encoder,htmx)
    case _: Fail{"Invalid response descriptor"}
