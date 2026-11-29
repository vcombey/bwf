import Base
import ../OpenApiTests/Client.bend as Api
import ../OpenApiTests/Samples.bend as S
import ../../scripts/Tooling/Process.bend as Child
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonFile.bend as JF
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as J

def required(keys: List<&2,String>, fields: Doc.Fields) -> Doc.Fields:
  match keys:
    case Nil{}: fields
    case key <> rest: required(rest,Doc.put(fields,key,J.Str{"https://example.org/user"}))

def user(schema: J.Json, invalid: Bool) -> J.Json:
  +fields = required(Doc.strings(Doc.items(Doc.get(schema,"required"))),[])
  id = Lex.select(String,invalid,_ => "9223372036854775808",_ => "9007199254740993")
  J.Obj{Doc.put(Doc.put(Doc.put(Doc.put(fields,"id",J.Number{id}),"site_admin",J.Boolean{False{}}),"gravatar_id",J.Null{}),"email",J.Null{})}

def collect(rows: List<&2,J.Json>, +schemas: J.Json, +index: Nat,names: List<&2,String>,defs: Doc.Fields,lines: List<&2,String>,version: String) -> List<&2,String>:
  match rows:
    case Nil{}: S.header(List.reverse(&2,String,names),defs,version) <> lines
    case +row <> rest:
      +name = Doc.text(Api.at(row,0n))
      +schema = Doc.get(schemas,name)
      +is_user = String.eq(name,"simple-user")
      valid = Lex.select(J.Json,is_user,_ => user(schema,False{}),_ => Api.at(row,1n))
      invalid = Lex.select(J.Json,is_user,_ => user(schema,True{}),_ => Api.at(row,2n))
      more = List.append(&2,String,S.basic(index,valid),[S.payload(index,invalid,False{})])
      collect(rest,schemas,Nat.add(index,1n),name <> names,(name,schema) <> defs,List.append(&2,String,lines,more),version)

def fixture(+schemas: J.Json) -> IO(String):
  Lex.select(IO(String),Doc.exists(Doc.get(schemas,"simple-user")),_ => do IO<String>: return "github",_ =>
    Lex.select(IO(String),Doc.exists(Doc.get(schemas,"invoice_setting_custom_field")),_ => do IO<String>: return "stripe",_ => IO.die(String,1,"No pinned Bend samples for this corpus")))

def verify(+root: String,+tmp: String,+doc: J.Json) -> IO(Unit):
  +schemas = Doc.get(Doc.get(doc,"components"),"schemas")
  +path = tmp ++ "/pinned-cases.jsonl"
  do IO<Unit>:
    name : String <- fixture(schemas)
    samples : J.Json <- JF.read(root ++ "/tests/OpenApiCorpus/" ++ name ++ ".json")
    lines : List<&2,String> = collect(Doc.items(samples),schemas,0n,[],[],[],Doc.text(Doc.get(doc,"openapi")))
    Host.write(path,String.join(lines,"\n"))
    Child.run([root ++ "/scripts/bend-tool","OpenApiTests",root,tmp,"codecs",path])
    IO.print("PASS pinned Bend codecs, 15 runtime cases")
