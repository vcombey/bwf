import Base
import ../../libs/http/Text.bend as Text
import ../../scripts/Tooling/Process.bend as Child
import ./Audit.bend as Audit
import ./Inventory.bend as Inv
import ./Pinned.bend as Pinned
import ./Summary.bend as Summary
import ../OpenApiTests/Client.bend as Api
import ../../scripts/Tooling/Channel.bend as C
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonFile.bend as JF
import ../../scripts/Tooling/Paths.bend as Paths
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as J

type Options is Data:
  Options{paths: List<&2,String>,report: String,issues: String,verify: Bool}

type Parser is Data:
  Parser{next: U32, options: Options}
def tag(+text: String) -> U32:
  Text.choose(U32,String.eq(text,"--report"),1,Text.choose(U32,String.eq(text,"--schema-issues"),2,
    Text.choose(U32,String.eq(text,"--verify-bend"),3,Text.choose(U32,String.starts_with(text,"--"),4,0))))
def option(kind: U32,text: String,opts: Options) -> Parser:
  match kind opts:
    case 0 Options{xs,r,i,v}: Parser{0,Options{text <> xs,r,i,v}}
    case 1 current: Parser{1,current}
    case 2 current: Parser{2,current}
    case 3 Options{xs,r,i,_}: Parser{0,Options{xs,r,i,True{}}}
    case _ current: Parser{4,current}
def argument(state: Parser,+text: String) -> Parser:
  match state:
    case Parser{0,opts}: option(tag(text),text,opts)
    case Parser{1,Options{xs,_,i,v}}: Parser{0,Options{xs,text,i,v}}
    case Parser{2,Options{xs,r,_,v}}: Parser{0,Options{xs,r,text,v}}
    case invalid: invalid
def finish(state: Parser) -> IO(Options):
  match state:
    case Parser{0,Options{first <> rest,r,i,v}}:
      do IO<Options>:
        return Options{List.reverse(&2,String,first <> rest),r,i,v}
    case _: IO.die(Options,2,"Expected input files, --report FILE, --schema-issues FILE or --verify-bend")
def flags(args: List<String>,state: Parser) -> IO(Options):
  match args:
    case Nil{}: finish(state)
    case word <> rest: flags(rest,argument(state,word))

def opened(reply: C.Channel & Api.Answer) -> IO(C.Channel):
  (worker,answer) = reply
  do IO<C.Channel>:
    _ : J.Json <- Api.success(answer)
    return worker

def output(reply: C.Channel & J.Json, path: String) -> IO(Unit):
  (worker,data) = reply
  do IO<Unit>:
    C.close(worker)
    JF.write(path,data)

def inventory(mode: String,worker: C.Channel,+doc: J.Json) -> IO(C.Channel & J.Json):
  match mode:
    case "inventory": Inv.assess(Inv.cases(doc),worker,[],"")
    case "audit": Audit.audit(doc,worker,J.Boolean{String.starts_with(Doc.text(Doc.get(doc,"openapi")),"3.0.")})
    case _: IO.die(C.Channel & J.Json,2,"Unknown corpus task")

def analyze(root: String,+path: String,mode: String,out: String) -> IO(Unit):
  do IO<Unit>:
    doc : J.Json <- JF.read(path)
    start : C.Channel <- Api.start(root)
    context : C.Channel & Api.Answer <- Api.ask(start,"contextFile",[J.Str{path}])
    worker : C.Channel <- opened(context)
    result : C.Channel & J.Json <- inventory(mode,worker,doc)
    output(result,out)

def task(program: String,root: String,file: String,mode: String,+out: String) -> IO(J.Json):
  do IO<J.Json>:
    Child.run([program,mode,root,file,out])
    JF.read(out)

def write(path: String, obj: J.Json) -> IO(Unit):
  match path:
    case SNil{}:
      do IO<Unit>:
        return Unit{}
    case file: JF.write(file,obj)

@unsafe
def files(opts: Options,+program: String,+root: String,+tmp: String,rows: Doc.Fields,issues: Doc.Fields) -> IO(Unit):
  match opts:
    case Options{Nil{},report,notes,_}:
      do IO<Unit>:
        write(report,J.Obj{rows})
        write(notes,J.Obj{issues})
    case Options{+path <> rest,report,+notes,+verify}:
      +name = Paths.basename(path)
      do IO<Unit>:
        +file : String <- Host.canonical_path(path)
        +data : J.Json <- task(program,root,file,"inventory",tmp ++ "/inventory")
        Summary.print(name,data)
        audit : J.Json <- Lex.select(IO(J.Json),String.is_empty(notes),_ => do IO<J.Json>: return J.Null{},_ => task(program,root,file,"audit",tmp ++ "/issues"))
        Lex.select(IO(Unit),verify,_ => Child.run([program,"samples",root,file,tmp]),_ => do IO<Unit>: return Unit{})
        files(Options{rest,report,notes,verify},program,root,tmp,(name,data) <> rows,(name,audit) <> issues)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "inventory" <> root <> file <> out <> Nil{}: analyze(root,file,"inventory",out)
    case _ <> "audit" <> root <> file <> out <> Nil{}: analyze(root,file,"audit",out)
    case _ <> "samples" <> root <> file <> tmp <> Nil{}:
      do IO<Unit>:
        doc : J.Json <- JF.read(file)
        Pinned.verify(root,tmp,doc)
    case program <> root <> tmp <> tail:
      do IO<Unit>:
        opts : Options <- flags(tail,Parser{0,Options{[],"","",False{}}})
        files(opts,program,root,tmp,[],[])
    case _: IO.die(Unit,2,"Expected project and scratch directory")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
