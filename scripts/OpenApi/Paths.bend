import Base
import ../OpenApiCode/Access.bend as Access
import ./Security.bend as Security
import ./App.bend as App
import ./Controller.bend as Controller
import ./FormMode.bend as FormMode
import ./Session.bend as S
import ./Mcp.bend as Mcp
import ./Parameters.bend as P
import ./Responses.bend as Resp
import ../Tooling/Document.bend as Doc
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def capture(+part: String) -> String:
  Lex.select(String,String.starts_with(part,"{") && String.ends_with(part,"}"),_ =>
    +id = String.take(String.drop(part,1n),Nat.sub(String.length(part),2n))
    Text.choose(String,Names.simple_identifier(id),id,""),_ => "")

def literal(part: String) -> Bool:
  match part:
    case SNil{}: True{}
    case SCon{+c,tail}: (Char.is_alpha(c) || Char.is_digit(c) || String.contains("._~-",Char.show(c))) && literal(tail)

def valid(parts: List<&2,String>) -> Bool:
  match parts:
    case Nil{}: True{}
    case +part <> rest: Bool.not(String.eq(part,".") || String.eq(part,"..")) &&
      (literal(part) || Bool.not(String.is_empty(capture(part)))) && valid(rest)

def shape(parts: List<&2,String>) -> List<&2,String>:
  match parts:
    case Nil{}: []
    case +part <> rest: Text.choose(String,String.is_empty(capture(part)),part,"{}") <> shape(rest)

def holes(parts: List<&2,String>) -> List<&2,String>:
  match parts:
    case Nil{}: []
    case part <> rest:
      +name = capture(part)
      +more = holes(rest)
      Text.choose(List<&2,String>,String.is_empty(name),more,name <> more)

def accepts(schema: Json.Json, text: String) -> S.Job<Bool>:
  do S.Job<Bool>:
    reply : Json.Json <- S.emit("accepts",[schema,Json.Str{text}])
    return Doc.truth(reply)

def compatible(+x: String, left: Json.Json, +y: String, right: Json.Json) -> S.Job<Bool>:
  +a = capture(x)
  +b = capture(y)
  Lex.select(S.Job<Bool>,String.is_empty(a),_ =>
    Lex.select(S.Job<Bool>,String.is_empty(b),_ => S.Job.pure(Bool,String.eq(x,y)),_ => accepts(Doc.get(right,b),x)),_ =>
    Lex.select(S.Job<Bool>,String.is_empty(b),_ => accepts(Doc.get(left,a),y),_ => S.Job.pure(Bool,True{})))

def overlap(xs: List<&2,String>, ys: List<&2,String>, +schemas: Json.Json, +other: Json.Json) -> S.Job<Bool>:
  match xs ys:
    case Nil{} Nil{}: S.Job.pure(Bool,True{})
    case x <> rest y <> more:
      do S.Job<Bool>:
        ok : Bool <- compatible(x,schemas,y,other)
        Lex.select(S.Job<Bool>,ok,_ => overlap(rest,more,schemas,other),_ => S.Job.pure(Bool,False{}))
    case _ _: S.Job.pure(Bool,False{})

def overlaps(paths: Doc.Fields, +path: String, +parts: List<&2,String>, +schemas: Json.Json) -> S.Job<Unit>:
  match paths:
    case Nil{}: S.Job.pure(Unit,Unit{})
    case (+p,data) <> rest:
      do S.Job<Unit>:
        conflict : Bool <- Lex.select(S.Job<Bool>,String.eq(p,path),_ => S.Job.pure(Bool,False{}),_ => overlap(parts,String.split(p,'/'),schemas,data))
        S.require(Bool.not(conflict),"Overlapping OpenAPI routes " ++ path ++ " and " ++ p)
        overlaps(rest,path,parts,schemas)

def capture_list(names: List<&2,String>, +fields: Json.Json, +seen: List<&2,String>, +msg: String) -> S.Job<List<&2,Json.Json>>:
  match names:
    case Nil{}: S.Job.pure(List<&2,Json.Json>,[])
    case +key <> rest:
      +value = Doc.get(fields,key)
      do S.Job<List<&2,Json.Json>>:
        S.require(Doc.exists(value) && Bool.not(S.contains(seen,key)),msg)
        tail : List<&2,Json.Json> <- capture_list(rest,fields,key <> seen,msg)
        return value <> tail

def names(xs: List<&2,Json.Json>) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case x <> rest: Doc.text(S.at(x,0n)) <> names(rest)

def query_form(xs: List<&2,Json.Json>) -> List<&2,Json.Json>:
  match xs:
    case Nil{}: []
    case +x <> rest: Json.Arr{[S.at(x,0n),S.at(x,5n)]} <> query_form(rest)

# Keep column types out of the public HTML validation metadata.
def column_types(items: List<&2,Json.Json>, +shared: Json.Json) -> Doc.Fields:
  match items:
    case Nil{}: []
    case +param <> rest:
      +kind = S.at(param,2n)
      +tail = column_types(rest,shared)
      Text.choose(Doc.Fields,Doc.truth(Doc.get(shared,Doc.text(kind))),(Doc.text(S.at(param,0n)),kind) <> tail,tail)

def form_info(+op: String, +method: String, captures: List<&2,Json.Json>, +query: List<&2,Json.Json>, form: P.Form, +body: Bool, controls: Json.Json, live: Bool, shared: Json.Json) -> Json.Json:
  P.Form{+params,allowed,_} = form
  +fields = Text.choose(List<&2,Json.Json>,String.eq(method,"GET"),query,Doc.items(params))
  +checked = Text.choose(Json.Json,String.eq(method,"GET"),Json.Arr{Doc.map2(~String,~Json.Json,~P.str,List.sort(~String,~String.is_le,names(query)))},allowed)
  Json.Obj{[("name",Json.Str{op}),("alias",Json.Str{""}),("captures",Json.Arr{Doc.map2(~String,~Json.Json,~P.str,names(captures))}),("query",Json.Arr{query_form(query)}),
    ("columnTypes",Json.Obj{column_types(fields,shared)}),("live",Json.Boolean{live}),("controls",controls),("allowed",Text.choose(Json.Json,String.eq(method,"POST") && Bool.not(body),Json.Arr{[]},checked)),("jsonBody",Json.Boolean{body && Bool.not(Doc.exists(params))})]}

def signature(form: P.Form) -> List<&2,Json.Json>:
  P.Form{params,allowed,component} = form
  [params,Json.Boolean{Doc.exists(allowed)},Json.Str{component}]

def action_dispatch(root: Json.Json, file: Result<&2,&2,String,String>) -> S.Job<Json.Json>:
  match root file:
    case Json.Str{dir} Done{relative}:
      +path = dir ++ "/" ++ relative
      do S.Job<Json.Json>:
        +known : Json.Json <- S.lookup("dispatches",path)
        Lex.select(S.Job<Json.Json>,Doc.exists(known),_ => S.Job.pure(Json.Json,known),_ =>
          S.Job{state => do IO<S.State & S.ResultOf(Json.Json)>:
            decision : Json.Json <- Controller.action_dispatch(path)
            return (state,Done{decision})})
    case _ _: S.Job.pure(Json.Json,Json.Obj{[]})

# Read the declared GETs once, including views hosted at another URL.
# The SQL planner supplies the same signature metadata on cached builds.
def get_views(items: List<&2,App.Action>, +root: Json.Json) -> S.Job<List<&2,Json.Json>>:
  match items:
    case Nil{}: S.Job.pure(List<&2,Json.Json>,[])
    case App.Action{_,_,verb,_,file,_,_,_,_} <> rest:
      do S.Job<List<&2,Json.Json>>:
        tail : List<&2,Json.Json> <- get_views(rest,root)
        page : Json.Json <- Lex.select(S.Job<Json.Json>,String.eq(String.to_upper(verb),"GET"),
          _ => action_dispatch(root,Done{file}),_ => S.Job.pure(Json.Json,Json.Null{}))
        return List.append(&2,Json.Json,Doc.items(Doc.get(page,"views")),tail)

def collect_views(result: Result<&2,&2,String,List<&2,App.Action>>, root: Json.Json) -> S.Job<Json.Json>:
  match result:
    case Fail{error}: S.fail(Json.Json,error)
    case Done{items}:
      do S.Job<Json.Json>:
        +views : List<&2,Json.Json> <- get_views(items,root)
        S.put("get-views",Json.Arr{views})
        return Json.Arr{views}

def live_form(method: String, +spec: Json.Json, +document: Json.Json, root: Json.Json, op: String, +dispatch: Json.Json) -> S.Job<Bool>:
  Lex.select(S.Job<Bool>,FormMode.compatible(method,spec,document),_ =>
    +ok = FormMode.resolved(Doc.get(Doc.get(spec,"responses"),"200"),document)
    Lex.select(S.Job<Bool>,Doc.exists(Doc.get(Doc.get(ok,"content"),"text/html")) && Doc.exists(Doc.get(dispatch,"views")),_ =>
      do S.Job<Bool>:
        +cached : Json.Json <- S.table("get-views")
        views : Json.Json <- Lex.select(S.Job<Json.Json>,Doc.exists(cached),_ => S.Job.pure(Json.Json,cached),
          _ => collect_views(App.describe(document),root))
        return FormMode.enabled(Names.first_upper(op),dispatch,Doc.items(views)),
      _ => S.Job.pure(Bool,True{})),
    _ => S.Job.pure(Bool,False{}))

def checked_policy(result: Security.Policy(), op: String) -> S.Job<Access.Mode>:
  match result:
    case Fail{error}: S.fail(Access.Mode,op ++ ": " ++ error)
    case Done{policy}: S.Job.pure(Access.Mode,policy)

def record(params: P.Params, +path: String, +method: String, +op: String, +spec: Json.Json, +declarations: Doc.Fields) -> S.Job<Unit>:
  P.Params{+fields,+schemas,+query,headers} = params
  +parts = String.split(path,'/')
  +names = holes(parts)
  +msg = op ++ ": path parameters disagree with " ++ path
  do S.Job<Unit>:
    S.require(Nat.is_eq(List.length(&2,String,names),List.length(&2,Sigma<&2,&2,String,_ => Json.Json>,fields)),msg)
    +caps : List<&2,Json.Json> <- capture_list(names,Json.Obj{fields},[],msg)
    +paths : Json.Json <- S.table("patterns")
    overlaps(S.fields(paths),path,parts,Json.Obj{schemas})
    S.put("patterns",Json.Obj{(path,Json.Obj{schemas}) <> S.fields(paths)})
    +raw : Json.Json = Doc.get(spec,"requestBody")
    +body : Json.Json <- Lex.select(S.Job<Json.Json>,Doc.exists(raw),_ => P.resolved(raw),_ => S.Job.pure(Json.Json,Json.Null{}))
    +document : Json.Json <- S.table("form-document")
    policy : Access.Mode <- checked_policy(Security.policy(spec,document),op)
    S.require(Bool.not(Doc.exists(Doc.get(Json.Obj{declarations},"header bwf-validate"))),op ++ ": BWF-Validate is reserved for form validation")
    +root : Json.Json <- S.table("controllerRoot")
    +dispatch : Json.Json <- action_dispatch(root,App.route_file(path,method))
    +live : Bool <- live_form(method,spec,document,root,op,dispatch)
    +form : P.Form <- P.form(body,op,live)
    +kind : String = S.string(dispatch,"context")
    +access : Access.Mode = Security.context(policy,kind,Doc.exists(Doc.get(Doc.get(body,"content"),"application/x-www-form-urlencoded")))
    +expected : String = Access.context(access)
    S.require(String.is_empty(kind) || String.eq(kind,expected),op ++ ": OpenAPI security requires " ++ expected ++ ", action declares " ++ kind)
    format : Bool = Bool.not(live) && Doc.truth(Doc.get(dispatch,"format"))
    reply : List<&2,Json.Json> <- Resp.add(op,spec,form,body,live,Doc.truth(Doc.get(dispatch,"submission")),format,access)
    mcp : Json.Json <- Mcp.project(spec,op,method,declarations,body,live)
    S.save("operations",op,Json.Arr{Json.Str{op} <> Json.Str{method} <> Json.Str{path} <> Json.Arr{caps} <> Json.Arr{query} <> Json.Arr{headers} <>
      List.append(&2,Json.Json,signature(form),List.append(&2,Json.Json,reply,[mcp]))})
    controls : Json.Json <- S.table(Text.choose(String,String.eq(method,"GET"),"query-controls ","form-controls ") ++ op)
    shared : Json.Json <- S.table("sharedNames")
    S.save("forms",method ++ " " ++ path,form_info(op,method,caps,query,form,Doc.exists(raw),controls,live,shared))

def present(v: Json.Json) -> Bool:
  match v:
    case Json.Null{}: False{}
    case Json.Obj{Nil{}}: False{}
    case Json.Arr{Nil{}}: False{}
    case Json.Str{SNil{}}: False{}
    case Json.Boolean{value}: value
    case _: True{}

def operation(+path: String, method: String, +spec: Json.Json, common: Doc.Fields) -> S.Job<Unit>:
  +id = S.string(spec,"operationId")
  +op = Names.identifier(id)
  do S.Job<Unit>:
    S.require(Bool.not(String.is_empty(id)),"Expected a nonempty operationId")
    S.require(Bool.not(present(Doc.get(spec,"callbacks"))),op ++ ": unsupported callbacks")
    existing : Json.Json <- S.lookup("operations",op)
    S.require(Bool.not(Doc.exists(existing)),"Duplicate operationId " ++ op)
    extra : Doc.Fields <- P.keys(Doc.items(Doc.get(spec,"parameters")),[])
    +fields : Doc.Fields = P.overlay(extra,common)
    params : P.Params <- P.read(fields,op,P.Params{[],[],[],[]})
    record(params,path,method,op,spec,fields)

def methods(xs: Doc.Fields, +path: String, +common: Doc.Fields) -> S.Job<Unit>:
  match xs:
    case Nil{}: S.Job.pure(Unit,Unit{})
    case (verb,spec) <> rest:
      do S.Job<Unit>:
        operation(path,verb,spec,common)
        methods(rest,path,common)

def paths(xs: Doc.Fields, +shapes: List<&2,String>, +oas32: Bool) -> S.Job<Unit>:
  match xs:
    case Nil{}: S.Job.pure(Unit,Unit{})
    case (+path,raw) <> rest:
      +parts = String.split(path,'/')
      +pattern = String.join(shape(parts),"/")
      do S.Job<Unit>:
        S.require(String.starts_with(path,"/") && Bool.not(String.starts_with(path,"//")) && valid(parts),"Unsupported route path '" ++ path ++ "'")
        S.require(Bool.not(S.contains(shapes,pattern)),"Ambiguous route " ++ path)
        +item : Json.Json <- P.resolved(raw)
        common : Doc.Fields <- P.keys(Doc.items(Doc.get(item,"parameters")),[])
        verbs : Json.Json <- S.graph("methods",[item,Json.Boolean{oas32}])
        methods(S.fields(verbs),path,common)
        paths(rest,pattern <> shapes,oas32)
