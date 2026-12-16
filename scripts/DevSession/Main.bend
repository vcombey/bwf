import Base
import ./Services.bend as S
import ../Tooling/Binary.bend as Binary
import ../Tooling/Channel.bend as C
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../Tooling/Process.bend as Child
import ../Tooling/Project.bend as P
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Project is Data:
  Project{root: String, entry: String, output: String, target: String, mode: String, env: List<&2,String>}

def database(+root: String) -> IO(U32 & (String & String)):
  do IO<U32 & (String & String)>:
    bin : String <- Binary.path(root,"BuildPostgres")
    +app : String <- P.root(root)
    IO.try(U32 & (String & String),Process.run(bin,["development",app ++ "/.bwf/postgres",app ++ "/.bwf/postgres-socket","55491"],"",4096,120000))

def address(root: String) -> IO(String):
  do IO<String>:
    result : U32 & (String & String) <- database(root)
    url : String <- Host.process_result(result)
    return String.trim_end(url)

def migrate(+root: String, url: String) -> IO(List<String>):
  do IO<List<String>>:
    app : String <- P.root(root)
    migrations : String <- P.migrations(root)
    return ["env","DATABASE_URL=" ++ url,root ++ "/scripts/bwf-migrate",migrations,app ++ "/.bwf/postgres","--initialize"]

def database_enabled() -> IO(Bool):
  do IO<Bool>:
    setting : String <- Host.environment("BWF_DEV_DATABASE","1")
    return Bool.not(String.eq(setting,"0"))

def runtime_database(+root: String, enabled: Bool) -> IO(String):
  match enabled:
    case False{}:
      do IO<String>:
        IO.print("Bwf dev: starting without PostgreSQL")
        return ""
    case True{}:
      do IO<String>:
        IO.print("Bwf dev: preparing PostgreSQL")
        +url : String <- address(root)
        args : List<String> <- migrate(root,url)
        Child.run(args)
        return url

def status(result: U32 & (String & String)) -> IO(String):
  (code,(out,err)) = result
  do IO<String>:
    IO.write(out)
    IO.write(err)
    return Text.choose(String,U32.is_eq(code,0),"ok","failed")

def command(args: List<String>) -> IO(String):
  match args:
    case program <> rest:
      do IO<String>:
        output : U32 & (String & String) <- IO.try(U32 & (String & String),Process.run(program,rest,"",16777216,600000))
        status(output)
    case _:
      do IO<String>:
        return "failed"

def migration(result: U32 & (String & String), root: String) -> IO(String):
  match result:
    case (0,(url,_)):
      do IO<String>:
        args : List<String> <- migrate(root,String.trim_end(url))
        command(args)
    case failure: status(failure)

def assets(+root: String, entry: String, css: Bool) -> IO(String):
  do IO<String>:
    +result : String <- command([root ++ "/scripts/bend-tool","Assets","build",root])
    Lex.select(IO(String),css && String.eq(result,"ok"),_ =>
      do IO<String>:
        app : String <- P.root(root)
        contains : String <- Host.run(root ++ "/scripts/bend-tool",["SqlSyntax","--contains",entry,app ++ "/tailwind/app.css"])
        return Text.choose(String,String.eq(String.trim(contains),"false"),"assets","ok"),_ => do IO<String>: return result)

def forward(answer: S.Services & String, compiler: C.Channel) -> IO(C.Channel & S.Services):
  (services,reply) = answer
  do IO<C.Channel & S.Services>:
    sent : C.Channel <- C.send(compiler,reply)
    return (sent,services)

def build_end(worker: C.Channel, services: S.Services) -> IO(S.Services & String):
  do IO<S.Services & String>:
    +code : U32 <- C.reap(worker)
    Lex.select(IO(Unit),U32.is_eq(code,0),_ => do IO<Unit>: return Unit{},_ => IO.print_err("Bwf dev: compilation failed"))
    return (services,Text.choose(String,U32.is_eq(code,0),"built","failed"))

@unsafe
def received(is_request: Bool, worker: C.Channel, line: String, services: S.Services) -> IO(S.Services & String):
  match is_request:
    case True{}:
      do IO<S.Services & String>:
        query : Json.Json <- JF.parsed(Json.parse(String.drop(line,12n)))
        reply : S.Services & String <- S.request(query,services)
        pair : C.Channel & S.Services <- forward(reply,worker)
        pump(pair)
    case False{}:
      do IO<S.Services & String>:
        IO.write(line)
        pump((worker,services))

@unsafe
def build_line(read: C.Channel & String, services: S.Services) -> IO(S.Services & String):
  match read:
    case (worker,SNil{}): build_end(worker,services)
    case (worker,+line): received(String.starts_with(line,"BWF-REQUEST "),worker,line,services)

@unsafe
def pump(pair: C.Channel & S.Services) -> IO(S.Services & String):
  (worker,services) = pair
  do IO<S.Services & String>:
    read : C.Channel & String <- C.read(worker)
    build_line(read,services)

def build(project: Project, flag: String, services: S.Services) -> IO(S.Services & String):
  Project{+root,entry,out,target,mode,env} = project
  args : List<&2,String> = List.append(&2,String,env,[root ++ "/scripts/bwf-compile",root,mode,entry,out,target,flag,"1"])
  do IO<S.Services & String>:
    IO.print("Bwf dev: compiling application")
    worker : C.Channel <- C.spawn("env" <> Hash.argv(args))
    pump((worker,services))

def asset_status(services: S.Services, result: Json.Json) -> IO(S.Services & String):
  match result:
    case Json.Str{SNil{}}: do IO<S.Services & String>: return (services,"ok")
    case Json.Str{error}:
      do IO<S.Services & String>:
        IO.print_err(error)
        return (services,"failed")
    case _: IO.die(S.Services & String,1,"Invalid asset reply")

def asset_reply(reply: S.Services & String) -> IO(S.Services & String):
  (services,value) = reply
  do IO<S.Services & String>:
    parsed : Json.Json <- JF.parsed(Json.parse(value))
    asset_status(services,parsed)

def build_assets(incremental: Bool, root: String, entry: String, css: Bool, services: S.Services) -> IO(S.Services & String):
  match incremental:
    case True{}:
      do IO<S.Services & String>:
        reply : S.Services & String <- S.request(Json.Obj{[("action",Json.Str{"assets"}),("root",Json.Str{root})]}, services)
        asset_reply(reply)
    case False{}:
      do IO<S.Services & String>:
        answer : String <- assets(root,entry,css)
        return (services,answer)

def message(words: List<&2,String>, project: Project, services: S.Services) -> IO(S.Services & String):
  match words:
    case "BUILD" <> fresh <> Nil{}: build(project,fresh,services)
    case "ASSETS" <> flag <> Nil{}:
      Project{root,entry,_,target,mode,_} = project
      +css = String.eq(flag,"1")
      build_assets(String.eq(target,"js") && String.eq(mode,"cached-development") && Bool.not(css),root,entry,css,services)
    case "MIGRATE" <> Nil{}:
      Project{+root,_,_,_,_,_} = project
      do IO<S.Services & String>:
        enabled : Bool <- database_enabled()
        answer : String <- Lex.select(IO(String),enabled,_ =>
          do IO<String>:
            db : U32 & (String & String) <- database(root)
            migration(db,root),_ =>
          do IO<String>:
            IO.print_err("Bwf dev: restart to enable PostgreSQL for new migrations")
            return "failed")
        return (services,answer)
    case _: IO.die(S.Services & String,1,"Invalid development watcher request")

@unsafe
def resumed(reply: S.Services & String, project: Project, watcher: C.Channel) -> IO(Unit):
  (services,text) = reply
  do IO<Unit>:
    sent : C.Channel <- C.send(watcher,text)
    watch(sent,services,project)

@unsafe
def control(started: Bool, +line: String, watcher: C.Channel, services: S.Services, +project: Project) -> IO(Unit):
  match started:
    case True{}:
      do IO<Unit>:
        IO.print("Bwf dev: spawned " ++ String.drop(String.trim_end(line),8n))
        watch(watcher,services,project)
    case False{}:
      do IO<Unit>:
        reply : S.Services & String <- message(String.split(String.trim_end(line),' '),project,services)
        resumed(reply,project,watcher)

@unsafe
def read(reply: C.Channel & String, services: S.Services, project: Project) -> IO(Unit):
  match reply:
    case (watcher,SNil{}):
      do IO<Unit>:
        result : U32 <- C.reap(watcher)
        S.close(services)
        Child.completed(result)
    case (watcher,+line): control(String.starts_with(line,"STARTED "),line,watcher,services,project)

@unsafe
def watch(watcher: C.Channel, services: S.Services, project: Project) -> IO(Unit):
  do IO<Unit>:
    line : C.Channel & String <- C.read(watcher)
    read(line,services,project)

# Resolve the content-addressed host binaries once, like the checker and
# watcher. Rebuilding the compiler tools requires a new development session.
def build_tools(+root: String, cached_js: Bool, env: List<&2,String>) -> IO(List<&2,String>):
  match cached_js:
    case True{}:
      do IO<List<&2,String>>:
        compiler : String <- Binary.path(root,"Compiler")
        bundle : String <- Binary.path(root,"JsBuild")
        return ("BWF_DEV_COMPILER=" ++ compiler) <> ("BWF_DEV_JS_BUILD=" ++ bundle) <> env
    case False{}:
      do IO<List<&2,String>>:
        return env

def session(+root: String, +entry: String, +output: String, +target: String, fresh: Bool, +cache: Bool, +url: String) -> IO(Unit):
  +native = String.eq(target,"native")
  do IO<Unit>:
    +env : List<&2,String> <- S.cc(root,native)
    app : String <- P.root(root)
    tools : List<&2,String> <- build_tools(root,cache && String.eq(target,"js"),env)
    services : S.Services <- S.start(root,native,cache,env,Bool.not(String.is_empty(url)))
    watcher : C.Channel <- C.spawn(["env","DATABASE_URL=" ++ url,root ++ "/scripts/bend-tool","DevWatch",app,entry,
      Text.choose(String,fresh,"fresh","reuse"),Text.choose(String,native,output,"bun"),Text.choose(String,native,"",output),"3"])
    watch(watcher,services,Project{root,entry,output,target,Text.choose(String,cache,"cached-development","development"),tools})

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> entry <> +out <> +target <> +fresh <> pkg <> stock <> Nil{}:
      do IO<Unit>:
        +source : String <- Host.canonical_path(entry)
        app : String <- P.root(root)
        enabled : Bool <- database_enabled()
        +url : String <- runtime_database(root,enabled)
        Lex.select(IO(Unit),String.eq(source,app ++ "/main.bend"),_ => session(root,source,out,target,String.eq(fresh,"1"),String.eq(stock,"0"),url),_ =>
          do IO<Unit>:
            Child.run([root ++ "/scripts/bend-tool","Assets","build",root])
            Child.run([root ++ "/scripts/bwf-compile",root,"compile",source,out,target,fresh,pkg])
            Child.exec("sh" <> "-c" <> "exec \"$@\" >&3 3>&-" <> "bwf-dev" <> "env" <> ("DATABASE_URL=" ++ url) <> Hash.argv(Text.choose(List<&2,String>,String.eq(target,"js"),["bun",out],[out]))))
    case _: IO.die(Unit,2,"Expected development configuration")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
