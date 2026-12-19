import Base
import ../OpenApiTests/Client.bend as Api
import ../OpenApiTests/Codecs.bend as Codecs
import ../OpenApiTests/Samples.bend as Samples
import ../../scripts/Tooling/Channel.bend as C
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as J

type Case is Data:
  Assess{name: String, doc: J.Json}
  Same{name: String}

def method(s: String) -> Bool:
  List.contains(~String,~String.eq,["get","put","post","delete","patch","head","options","trace","query"],s)

def common(xs: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case (+k,v) <> rest:
      +tail = common(rest)
      Text.choose(Doc.Fields,method(k),tail,(k,v) <> tail)

def with_paths(base: Doc.Fields, key: String, item: Doc.Fields) -> J.Json:
  J.Obj{("paths",J.Obj{[(key,J.Obj{item})]}) <> base}

def secured(value: J.Json) -> Bool:
  match value:
    case J.Null{}: False{}
    case J.Arr{Nil{}}: False{}
    case J.Obj{Nil{}}: False{}
    case _: True{}

def methods(xs: Doc.Fields,+path: String,+base: Doc.Fields,+shared: Doc.Fields,tail: List<&2,Case>) -> List<&2,Case>:
  match xs:
    case Nil{}: tail
    case (+m,+op) <> rest:
      +more = methods(rest,path,base,shared,tail)
      Lex.select(List<&2,Case>,method(m),_ =>
        +key = String.to_upper(m) ++ " " ++ path
        +wire = "wire " ++ key
        +security = Maybe.default(&2,J.Json,J.field(op,"security"),Doc.get(J.Obj{base},"security"))
        clean : J.Json = J.Obj{Doc.put(Samples.object_fields(op),"security",J.Arr{[]})}
        Assess{key,with_paths(base,path,(m,op) <> shared)} <>
          Lex.select(Case,secured(security),_ => Assess{wire,with_paths(base,path,(m,clean) <> shared)},_ => Same{wire}) <> more,_ => more)

def paths(xs: Doc.Fields,+base: Doc.Fields,tail: List<&2,Case>) -> List<&2,Case>:
  match xs:
    case Nil{}: tail
    case (path,item) <> rest:
      +entries = Samples.object_fields(item)
      methods(entries,path,base,common(entries),paths(rest,base,tail))

def schemas(xs: Doc.Fields,+base: Doc.Fields) -> List<&2,Case>:
  match xs:
    case Nil{}: []
    case (+name,_) <> rest:
      +media : J.Json = J.Obj{[("application/json",J.Obj{[("schema",Codecs.ref(name))]})]}
      op : J.Json = J.Obj{[("operationId",J.Str{"probe"}),("requestBody",J.Obj{[("required",J.Boolean{True{}}),("content",media)]}),
        ("responses",J.Obj{[("200",J.Obj{[("description",J.Str{"OK"}),("content",media)]})]})]}
      Assess{"schema " ++ name,with_paths(base,"/",[("post",op)])} <> schemas(rest,base)

def cases(+doc: J.Json) -> List<&2,Case>:
  +base : Doc.Fields = [("info",Doc.get(doc,"info")),("openapi",Doc.get(doc,"openapi"))]
  schemes = Doc.get(Doc.get(doc,"components"),"securitySchemes")
  policy_components : J.Json = J.Obj{[("securitySchemes",schemes)]}
  +policy : Doc.Fields = ("security",Maybe.default(&2,J.Json,J.field(doc,"security"),J.Arr{[]})) <> ("components",policy_components) <> base
  +routes = Doc.get(doc,"paths")
  full : J.Json = J.Obj{("paths",routes) <> ("webhooks",Doc.get(doc,"webhooks")) <> policy}
  Assess{"document",full} <> paths(Samples.object_fields(routes),policy,schemas(Samples.object_fields(Doc.get(Doc.get(doc,"components"),"schemas")),base))

def status(answer: Api.Answer) -> String:
  match answer:
    case Api.Ok{_}: "generated"
    case Api.Error{e}: e

@unsafe
def assess(xs: List<&2,Case>, worker: C.Channel, rows: Doc.Fields, +previous: String) -> IO(C.Channel & J.Json):
  match xs:
    case Nil{}:
      do IO<C.Channel & J.Json>:
        return (worker,J.Obj{List.reverse(&2,Sigma<&2,&2,String,_ => J.Json>,rows)})
    case Same{name} <> rest: assess(rest,worker,(name,J.Str{previous}) <> rows,previous)
    case Assess{name,data} <> rest:
      do IO<C.Channel & J.Json>:
        answer : C.Channel & Api.Answer <- Api.ask(worker,"assess",[data])
        next(answer,name,rest,rows)

def next(reply: C.Channel & Api.Answer, name: String, rest: List<&2,Case>, rows: Doc.Fields) -> IO(C.Channel & J.Json):
  (worker,answer) = reply
  +message = status(answer)
  assess(rest,worker,(name,J.Str{message}) <> rows,message)
