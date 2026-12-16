import Base
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/Worker.bend as W
import ../OpenApiCode/JsonDocument.bend as Strict
import ./Session.bend as S
import ./Types.bend as Types
import ./Contract.bend as Contract
import ./App.bend as App
import ./Sync.bend as Sync
import ./Imports.bend as Imports
import ../Tooling/Binary.bend as Binary
import ../Tooling/Channel.bend as C
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonFile.bend as JF
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../Tooling/SourceText.bend as SourceText
import ../../libs/json/Json.bend as Json

def start(+root: String) -> IO(S.State):
  do IO<S.State>:
    graph : String <- Binary.path(root,"OpenApiGraph")
    code : String <- Binary.path(root,"OpenApiCode")
    g : C.Channel <- C.spawn([graph,"--worker"])
    c : C.Channel <- C.spawn([code,"--worker"])
    return S.State{g,c,[]}

def clean(state: S.State, split: Bool) -> S.State:
  S.State{g,c,_} = state
  S.State{g,c,[("splitDocument",Json.Boolean{split})]}

# Only a project's primary contract owns the adjacent routes directory.
def application(state: S.State, +path: String) -> S.State:
  +primary = S.contains(["openapi.yaml","openapi.yml","openapi.json"],Paths.basename(path))
  S.store(state,"controllerRoot",Lex.select(Json.Json,primary,_ => Json.Str{Host.parent(path)},_ => Json.Null{}))

def close(state: S.State) -> IO(Unit):
  S.State{g,c,_} = state
  do IO<Unit>:
    C.close(g)
    C.close(c)

def parsed(path: String, result: W.Output) -> IO(Json.Json):
  match result:
    case Done{v}:
      do IO<Json.Json>:
        return v
    case Fail{e}: IO.die(Json.Json,1,path ++ ": " ++ e)

def converted(result: U32 & (String & String), path: String) -> IO(Json.Json):
  match result:
    case (0,(out,_)): parsed(path,Json.parse(out))
    case (code,(_,error)): IO.die(Json.Json,code,path ++ ": " ++ String.trim_end(error))

def yaml(root: String, input: String, path: String) -> IO(Json.Json):
  do IO<Json.Json>:
    tool : String <- Binary.path(root,"OpenApiYaml")
    reply : U32 & (String & String) <- IO.try(U32 & (String & String),Process.run(tool,["--json",input],"",67108864,120000))
    converted(reply,path)

def document(+root: String, +snapshot: String, +path: String, +text: String) -> IO(Json.Json):
  Lex.select(IO(Json.Json),String.ends_with(path,".json"),_ => parsed(path,Strict.parse(text)),_ =>
    do IO<Json.Json>:
      Host.write(snapshot,text)
      yaml(root,snapshot,path))

def routes(root: String, +path: String, module: Bool) -> IO(Unit):
  do IO<Unit>:
    doc : Json.Json <- Lex.select(IO(Json.Json),String.ends_with(path,".json"),_ =>
      do IO<Json.Json>:
        text : String <- SourceText.read(path,"Invalid UTF-8 in " ++ path)
        parsed(path,Strict.parse(text)),
      _ => yaml(root,path,path))
    code : String <- App.source(path,module,App.describe(doc))
    IO.write(code)

def compile_doc(+doc: Json.Json, imports: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    _ : Json.Json <- S.graph("document",[doc])
    S.put("legacy",Json.Boolean{String.starts_with(S.string(doc,"openapi"),"3.0.")})
    Contract.compile(doc,imports,JsonIO.encode(doc))

def sync_finished(result: S.ResultOf(Json.Json), path: String, doc: Json.Json) -> IO(Unit):
  match result:
    case Done{Json.Arr{Json.Str{code} <> _ <> Nil{}}}: Sync.run(path, code, App.describe(doc))
    case Fail{error}: IO.die(Unit, 1, path ++ ": " ++ error)
    case _: IO.die(Unit, 1, "Invalid OpenAPI compiler output")

def sync_result(answer: S.State & S.ResultOf(Json.Json), +path: String, doc: Json.Json) -> IO(Unit):
  (state, result) = answer
  do IO<Unit>:
    close(state)
    sync_finished(result, path, doc)

def sync(+root: String, +app: String) -> IO(Unit):
  do IO<Unit>:
    +path : String <- Imports.contract(app)
    +doc : Json.Json <- Lex.select(IO(Json.Json), String.ends_with(path, ".json"), _ =>
      do IO<Json.Json>:
        text : String <- SourceText.read(path, "Invalid UTF-8 in " ++ path)
        parsed(path, Strict.parse(text)),
      _ => yaml(root, path, path))
    state : S.State <- start(root)
    answer : S.State & S.ResultOf(Json.Json) <- S.Job.run(Json.Json, compile_doc(doc, Json.Obj{[]}), application(state,path))
    sync_result(answer, path, doc)

@unsafe
def stage(rows: Doc.Fields, state: S.State, +root: String, +tmp: String, sources: Doc.Fields, forms: Doc.Fields) -> IO(Unit):
  match rows:
    case Nil{}:
      do IO<Unit>:
        close(state)
        JF.write(tmp ++ "/generated",Json.Obj{sources})
        JF.write(tmp ++ "/forms",Json.Obj{forms})
    case (+path,Json.Arr{Json.Str{text} <> imports <> formats <> Nil{}}) <> rest:
      do IO<Unit>:
        +input : String <- Imports.input(path)
        doc : Json.Json <- document(root,tmp ++ "/openapi-input",input,text)
        split : Bool <- Host.is_file(tmp ++ "/split-document")
        context : S.State = S.store(application(clean(state,split),input),"formats",formats)
        answer : S.State & S.ResultOf(Json.Json) <- S.Job.run(Json.Json,compile_doc(doc,imports),context)
        staged(answer,path,input,rest,root,tmp,sources,forms)
    case _: IO.die(Unit,1,"Invalid OpenAPI source manifest")

def staged(answer: S.State & S.ResultOf(Json.Json), +path: String, input: String, rest: Doc.Fields, root: String, tmp: String, sources: Doc.Fields, forms: Doc.Fields) -> IO(Unit):
  match answer:
    case (state,Done{Json.Arr{src <> operations <> Nil{}}}): stage(rest,state,root,tmp,(path,src) <> sources,(path,operations) <> forms)
    case (state,Fail{error}):
      do IO<Unit>:
        close(state)
        IO.die(Unit,1,input ++ ": " ++ error)
    case _: IO.die(Unit,1,"Invalid OpenAPI compiler output")

def publish_result(answer: S.ResultOf(Json.Json), +path: String, +target: String, +tmp: String) -> IO(Unit):
  match answer:
    case Done{Json.Arr{Json.Str{code} <> _ <> Nil{}}}:
      do IO<Unit>:
        Host.command("mkdir",["-p","--",Host.parent(target)])
        Host.write(tmp ++ "/source",code)
        Host.command("sh",["-c","cmp -s \"$1\" \"$2\" || mv -f -- \"$1\" \"$2\"","bwf-publish-source",tmp ++ "/source",target])
        IO.print(target)
    case Fail{error}: IO.die(Unit,1,path ++ ": " ++ error)
    case _: IO.die(Unit,1,"Invalid OpenAPI compiler output")

def publish(answer: S.State & S.ResultOf(Json.Json), path: String, target: String, tmp: String) -> IO(Unit):
  (state,result) = answer
  do IO<Unit>:
    close(state)
    publish_result(result,path,target,tmp)

def editor_source(+root: String, +app: String, +path: String, +directory: String, +tmp: String) -> IO(Unit):
  do IO<Unit>:
    +file : String <- Host.canonical_path(path)
    exists : Bool <- Host.is_file(file)
    Lex.select(IO(Unit),exists && String.starts_with(file,app ++ "/") &&
      (String.ends_with(file,".yaml") || String.ends_with(file,".yml") || String.ends_with(file,".json")),_ =>
      do IO<Unit>:
        +target : String = directory ++ "/" ++ String.drop(file,Nat.add(String.length(app),1n)) ++ ".bend"
        +imports : Doc.Fields = Imports.libraries()
        text : String <- SourceText.read(file,"Invalid UTF-8 in " ++ file)
        doc : Json.Json <- document(root,tmp ++ "/openapi-input",file,text)
        state : S.State <- start(root)
        answer : S.State & S.ResultOf(Json.Json) <- S.Job.run(Json.Json,compile_doc(doc,Json.Obj{imports}),application(state,file))
        publish(answer,file,target,tmp),_ => IO.die(Unit,1,"Expected a YAML or JSON contract inside the Bwf project"))

def dispatch(cmd: W.Command) -> S.Job<Json.Json>:
  match cmd:
    case W.Call{"contextFile",args}: S.graph("contextFile",args)
    case W.Call{"compile",doc <> Nil{}}: compile_doc(doc,S.empty())
    case W.Call{"assess",+doc <> Nil{}}:
      do S.Job<Json.Json>:
        S.put("legacy",Json.Boolean{String.starts_with(S.string(doc,"openapi"),"3.0.")})
        _ : Json.Json <- Contract.compile(doc,S.empty(),"")
        return Json.Str{"generated"}
    case W.Call{"audit",raw <> legacy <> Nil{}}:
      do S.Job<Json.Json>:
        S.put("legacy",legacy)
        +codec : Json.Json <- Types.node(raw,"AuditValue",[])
        Types.include_reader(Doc.text(S.at(codec,0n)))
        return Json.Str{"generated"}
    case _: S.fail(Json.Json,"Invalid OpenAPI request")

def response(out: S.ResultOf(Json.Json)) -> IO(Unit):
  match out:
    case Done{v}: W.response(Done{v})
    case Fail{e}: W.response(Fail{e})

@unsafe
def serve(input: W.Line, state: S.State) -> IO(Unit):
  match input:
    case (file,None{}):
      do IO<Unit>:
        File.close(file)
        close(state)
    case (file,Some{cmd}):
      do IO<Unit>:
        result : S.State & S.ResultOf(Json.Json) <- S.Job.run(Json.Json,dispatch(cmd),clean(state,False{}))
        resume(result,file)

def resume(result: S.State & S.ResultOf(Json.Json), file: File) -> IO(Unit):
  (state,reply) = result
  do IO<Unit>:
    response(reply)
    input : W.Line <- W.read(file)
    serve(input,state)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "--worker" <> root <> Nil{}:
      do IO<Unit>:
        state : S.State <- start(root)
        file : File <- IO.try(File,File.open("/dev/stdin","r"))
        input : W.Line <- W.read(file)
        serve(input,state)
    case _ <> "--stage" <> +root <> +tmp <> Nil{}:
      do IO<Unit>:
        rows : Json.Json <- JF.read(tmp ++ "/contracts")
        state : S.State <- start(root)
        stage(S.fields(rows),state,root,tmp,[],[])
    case _ <> "--source" <> root <> app <> path <> directory <> tmp <> Nil{}: editor_source(root,app,path,directory,tmp)
    case _ <> "--routes" <> root <> path <> Nil{}: routes(root,path,False{})
    case _ <> "--routes-module" <> root <> path <> Nil{}: routes(root,path,True{})
    case _ <> "--sync" <> root <> app <> Nil{}: sync(root,app)
    case _: IO.die(Unit,1,"Expected project and OpenAPI document request")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
