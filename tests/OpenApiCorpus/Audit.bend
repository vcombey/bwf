import Base
import ../OpenApiTests/Client.bend as Api
import ../../scripts/Tooling/Channel.bend as C
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/JsonIO.bend as JsonIO
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as J

def has(xs: List<&2,String>, key: String) -> Bool:
  List.contains(~String,~String.eq,xs,key)

def pointer(p: String, key: String) -> String:
  p ++ "/" ++ String.join(String.split(String.join(String.split(key,'~'),"~0"),'/'),"~1")

type Mode is Data:
  Walk{}
  Schema{}
  Children{}

def object_schema(v: J.Json) -> Bool:
  match v:
    case J.Obj{_}: True{}
    case J.Boolean{_}: True{}
    case _: False{}

def bool_schema(v: J.Json) -> Bool:
  match v:
    case J.Boolean{_}: True{}
    case _: False{}

@unsafe
def visit(mode: Mode, +v: J.Json, +p: String, tail: Doc.Fields) -> Doc.Fields:
  match mode v:
    case Schema{} J.Obj{xs}: (p,v) <> members(Schema{},xs,p,tail)
    case Schema{} _: (p,v) <> tail
    case other J.Obj{xs}: members(other,xs,p,tail)
    case other J.Arr{xs}: indices(other,xs,0n,p,tail)
    case _ _: tail

def child_mode(mode: Mode) -> Mode:
  match mode:
    case Walk{}: Walk{}
    case _: Schema{}

def indices(+mode: Mode,xs: List<&2,J.Json>,+i: Nat,+p: String,tail: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: tail
    case v <> rest: visit(child_mode(mode),v,pointer(p,Nat.show(i)),indices(mode,rest,Nat.add(i,1n),p,tail))

def at(mode: Mode,+k: String,+v: J.Json,+p: String,+tail: Doc.Fields,+location: String) -> Doc.Fields:
  match mode:
    case Children{}: visit(Schema{},v,location,tail)
    case Walk{}:
      Lex.select(Doc.Fields,String.eq(p,"/components/schemas") || String.eq(k,"schema"),_ => visit(Schema{},v,location,tail),_ =>
        Lex.select(Doc.Fields,has(["example","examples","default"],k) || String.starts_with(k,"x-"),_ => tail,_ => visit(Walk{},v,location,tail)))
    case Schema{}:
      Lex.select(Doc.Fields,has(["properties","patternProperties","dependentSchemas","$defs","definitions","oneOf","anyOf","allOf","prefixItems"],k),
        _ => visit(Children{},v,location,tail),_ =>
        Lex.select(Doc.Fields,has(["items","contains","additionalProperties","additionalItems","propertyNames","not","if","then","else","unevaluatedProperties","unevaluatedItems"],k) &&
          object_schema(v) && Bool.not(String.eq(k,"additionalProperties") && bool_schema(v)),_ => visit(Schema{},v,location,tail),_ => tail))

def one(mode: Mode,+k: String,+v: J.Json,+p: String,+tail: Doc.Fields) -> Doc.Fields:
  at(mode,k,v,p,tail,pointer(p,k))

def members(+mode: Mode,xs: Doc.Fields,+p: String,tail: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: tail
    case (key,v) <> rest: one(mode,key,v,p,members(mode,rest,p,tail))

def Field() -> Data:
  Sigma<&2,&2,String,_ => J.Json>

def before(x: Field,y: Field) -> Bool:
  (kx,_) = x
  (ky,_) = y
  String.is_le(kx,ky)

@unsafe
def sorted(v: J.Json) -> J.Json:
  match v:
    case J.Obj{xs}: J.Obj{List.sort(~Field,~before,sorted_fields(xs))}
    case J.Arr{xs}: J.Arr{sorted_items(xs)}
    case other: other

def sorted_items(xs: List<&2,J.Json>) -> List<&2,J.Json>:
  match xs:
    case Nil{}: []
    case v <> tail: sorted(v) <> sorted_items(tail)

def sorted_fields(xs: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case (key,v) <> rest: (key,sorted(v)) <> sorted_fields(rest)

type Location is Data:
  Location{signature: String,path: String,schema: J.Json}

def locations(xs: Doc.Fields) -> List<&2,Location>:
  match xs:
    case Nil{}: []
    case (path,+schema) <> rest: Location{JsonIO.encode(sorted(schema)),path,schema} <> locations(rest)

def precedes(a: Location,b: Location) -> Bool:
  Location{x,_,_} = a
  Location{y,_,_} = b
  String.is_le(x,y)

type Stats is Data:
  Stats{count: Nat,distinct: Nat,issues: Doc.Fields}

def record(stats: Stats,path: String,+note: String,delta: Nat) -> Stats:
  Stats{n,u,+issues} = stats
  Stats{Nat.add(n,1n),Nat.add(u,delta),Lex.select(Doc.Fields,String.eq(note,"generated"),_ => issues,_ => (path,J.Str{note}) <> issues)}

def finish(stats: Stats) -> J.Json:
  Stats{n,u,issues} = stats
  J.Obj{[("schema_locations",J.Number{Nat.show(n)}),("distinct_definitions",J.Number{Nat.show(u)}),("issues",J.Obj{issues})]}

def note(answer: Api.Answer) -> String:
  match answer:
    case Api.Ok{_}: "generated"
    case Api.Error{e}: e

@unsafe
def scan(xs: List<&2,Location>, worker: C.Channel, stats: Stats, +legacy: J.Json, +previous: String, +message: String) -> IO(C.Channel & J.Json):
  match xs:
    case Nil{}:
      do IO<C.Channel & J.Json>:
        return (worker,finish(stats))
    case Location{+key,path,schema} <> rest:
      scan_one(String.eq(key,previous),worker,stats,key,path,schema,rest,legacy,message)

@unsafe
def scan_one(seen: Bool, worker: C.Channel, stats: Stats, key: String, path: String, schema: J.Json, rest: List<&2,Location>, +legacy: J.Json, +message: String) -> IO(C.Channel & J.Json):
  match seen:
    case True{}: scan(rest,worker,record(stats,path,message,0n),legacy,key,message)
    case False{}:
      do IO<C.Channel & J.Json>:
        reply : C.Channel & Api.Answer <- Api.ask(worker,"audit",[schema,legacy])
        scanned(reply,stats,key,path,rest,legacy)

def scanned(reply: C.Channel & Api.Answer,stats: Stats,key: String,path: String,rest: List<&2,Location>,legacy: J.Json) -> IO(C.Channel & J.Json):
  (worker,a) = reply
  +message = note(a)
  scan(rest,worker,record(stats,path,message,1n),legacy,key,message)

def audit(doc: J.Json,worker: C.Channel,legacy: J.Json) -> IO(C.Channel & J.Json):
  scan(List.sort(~Location,~precedes,locations(visit(Walk{},doc,"",[]))),worker,Stats{0n,0n,[]},legacy,"","")
