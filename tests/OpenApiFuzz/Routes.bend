import Base
import ../../scripts/Tooling/Names.bend as Names
import ./Generator.bend as G
import ../OpenApiTests/Client.bend as Client
import ../OpenApiTests/Samples.bend as Samples
import ../Probe.bend as Probe
import ../../scripts/HtmlSyntax/Forms.bend as Forms
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonEqual.bend as Eq
import ../../scripts/Tooling/JsonFile.bend as JF
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as J

def pair(seed: U32, key: String) -> String:
  key ++ "={value" ++ U32.show(U32.mod(seed,1000)) ++ "}"

type Query is Data:
  Query{args: List<&2,String>, keys: List<&2,String>}

@unsafe
def query(xs: List<&2,String>, +seed: U32) -> Query:
  match xs:
    case Nil{}: Query{[],[]}
    case +key <> rest:
      add_query(query(rest,G.next(seed)),key,seed)

def add_query(parts: Query, +key: String, +seed: U32) -> Query:
  Query{args,+keys} = parts
  +bound = "value" ++ U32.show(U32.mod(seed,1000))
  +item = pair(seed,key)
  +used = String.eq(key,"page") || U32.is_eq(U32.mod(U32.div(seed,65536),2),1)
  Query{Text.choose(String,used,bound,"None{}") <> args,Lex.select(List<&2,String>,used,_ =>
    Text.choose(List<&2,String>,U32.is_eq(U32.mod(U32.div(seed,256),2),0),item <> keys,List.append(&2,String,keys,[item])),_ => keys)}

def rejected(result: Forms.Checked(String)) -> Bool:
  match result:
    case Fail{_}: True{}
    case _: False{}

def checked(value: Forms.Checked(String)) -> Result<&1,&1,U32 & String,String>:
  match value:
    case Done{s}: Done{s}
    case Fail{e}: Fail{(1,e)}

@unsafe
def rounds(n: Nat, +seed: U32, +route: J.Json) -> IO(Unit):
  match n:
    case 0n:
      do IO<Unit>:
        return Unit{}
    case 1n+left:
      round(query(["page","sort-by","order","filter","active"],seed),left,seed,route)

@unsafe
def round(parts: Query, left: Nat, +seed: U32, +route: J.Json) -> IO(Unit):
  Query{args,bindings} = parts
  +q = String.join(bindings,"&")
  +path : String = "/articles/{id}?"
  +want = "Api.location(Api.To" ++ Names.first_upper(Forms.label(route)) ++ "{" ++ String.join("id" <> args,", ") ++ "})"
  do IO<Unit>:
    +got : String <- IO.pass(String,checked(Forms.call(Forms.GetLink{},route,path ++ q,q)))
    Probe.expect(String.eq(want,got),"Unexpected shuffled URL " ++ got)
    Probe.expect(rejected(Forms.call(Forms.GetLink{},route,path ++ q,q ++ "&page={again}")),"Duplicate query accepted")
    Probe.expect(rejected(Forms.call(Forms.GetLink{},route,path ++ q,q ++ "&unknown={missing}")),"Unknown query accepted")
    rounds(left,G.next(seed),route)

def test(compiled: Client.Answer, +count: Nat, seed: U32) -> IO(Unit):
  do IO<Unit>:
    api : J.Json <- Client.success(compiled)
    route : J.Json = Doc.get(Client.at(api,1n),"GET /articles/{id}")
    rounds(count,seed,J.Obj{Doc.put(Samples.object_fields(route),"alias",J.Str{"Api"})})
    IO.print("PASS " ++ Nat.show(count) ++ " shuffled URL templates and their duplicate and unknown query variants")

def yaml(+root: String,+tmp: String,text: String,want: J.Json) -> IO(Unit):
  +input = tmp ++ "/scalars.yaml"
  do IO<Unit>:
    Host.write(input,text)
    raw : String <- Host.run(root ++ "/scripts/bend-tool",["OpenApiYaml","--json",input])
    got : J.Json <- JF.parsed(J.parse(raw))
    Probe.expect(Eq.equal(got,want),"Unexpected YAML scalar resolution")
