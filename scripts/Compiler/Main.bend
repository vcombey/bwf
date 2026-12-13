import Base
import ../Tooling/Profile.bend as Profile
import ../Tooling/JsonFile.bend as JF
import ../Tooling/Process.bend as Child
import ./Build.bend as Build
import ./Bridge.bend as Bridge
import ../Driver/Database.bend as Owner
import ../Driver/Staging.bend as Stage
import ../Tooling/Channel.bend as Channel
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/Project.bend as Project
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def isolated(reply: Channel.Channel & String, root: String, tmp: String) -> IO(Json.Json):
  (worker,url) = reply
  do IO<Json.Json>:
    positions : Json.Json <- Stage.materialize(root,tmp,url)
    Channel.close(worker)
    return positions

def prepare(+root: String, +tmp: String, database: Bool, dev: Bool) -> IO(Json.Json):
  Lex.select(IO(Json.Json),database,_ => Lex.select(IO(Json.Json),dev,_ =>
    do IO<Json.Json>:
      url : String <- Bridge.database()
      Stage.materialize(root,tmp,url),_ =>
    do IO<Json.Json>:
      migrations : String <- Project.migrations(root)
      owner : Owner.Config <- Owner.config(root,migrations)
      ready : Channel.Channel & String <- Owner.start(owner)
      isolated(ready,root,tmp)),_ => Stage.materialize(root,tmp,""))

type Source is Data:
  Source{path: String, dir: String, positions: Json.Json}

def staged(+root: String, +tmp: String, db: Bool, api: Bool, dev: Bool, incremental: Bool) -> IO(Json.Json):
  match incremental:
    case True{}:
      do IO<Json.Json>:
        url : String <- Lex.select(IO(String),db,_ => Bridge.database(),_ => do IO<String>: return "")
        reply : Json.Json <- Bridge.request(Json.Obj{[("action",Json.Str{"stage"}),("root",Json.Str{root}),
          ("tmp",Json.Str{tmp}),("url",Json.Str{url}),("api",Json.Boolean{api})]})
        Build.emitted(reply,Json.Null{})
        JF.read(tmp ++ "/positions")
    case False{}:
      do IO<Json.Json>:
        Lex.select(IO(Unit),api,_ => Child.run([root ++ "/scripts/bend-tool","OpenApi","--stage",root,tmp]),_ => do IO<Unit>: return Unit{})
        prepare(root,tmp,db,dev)

def sources(result: Stage.Plan, +root: String, +tmp: String, dev: Bool, incremental: Bool) -> IO(Source):
  match result:
    case Stage.Direct{path}:
      do IO<Source>:
        return Source{path,"",Json.Null{}}
    case Stage.Staged{path,db,api}:
      do IO<Source>:
        positions : Json.Json <- staged(root,tmp,db,api,dev,incremental)
        return Source{path,tmp ++ "/source",positions}

def compile(source: Source, +cfg: Build.Config, cache: Build.Cache, +artifacts: String) -> IO(Unit):
  Source{+path,dir,+loc} = source
  Build.Config{+root,_,+output,+mode,+target,_,_} = cfg
  Lex.select(IO(Unit),Build.compiling(mode),_ =>
    Lex.select(IO(Unit),String.eq(target,"js"),_ => Build.js(root,mode,path,output,artifacts,loc),_ =>
      Build.native(cfg,cache,path,dir,artifacts,artifacts ++ "/" ++ Paths.basename(output),loc)),
    _ => Lex.select(IO(Unit),String.eq(mode,"check"),_ => Build.check(root,path,loc),_ => Build.emit(root ++ "/.bwf/toolchains/2.0.41/bin/bend",mode,path,output,loc)))

def inspect(+root: String, entry: String, +tmp: String, store: String, incremental: Bool) -> IO(Stage.Plan):
  match incremental:
    case True{}:
      do IO<Stage.Plan>:
        reply : Json.Json <- Bridge.request(Json.Obj{[("action",Json.Str{"plan"}),("root",Json.Str{root}),
          ("entry",Json.Str{entry}),("tmp",Json.Str{tmp}),("store",Json.Str{store})]})
        Build.emitted(reply,Json.Null{})
        result : Json.Json <- JF.read(tmp ++ "/result")
        Stage.plan(result)
    case False{}: Stage.inspect(root,entry,tmp,True{},store)

def execute(+cfg: Build.Config, +cache: Build.Cache, +tmp: String, artifacts: String) -> IO(Unit):
  Build.Config{+root,entry,+out,+mode,target,fresh,store} = cfg
  Build.Cache{bin,_,_,_,+prior} = cache
  do IO<Unit>:
    hit : String <- Lex.select(IO(String),fresh || String.is_empty(prior),_ => do IO<String>: return "",_ => Build.reuse(bin,out,"",prior))
    Lex.select(IO(Unit),String.is_empty(hit),_ =>
      do IO<Unit>:
        tick : Nat <- Profile.start()
        +incremental : Bool = String.eq(mode,"cached-development") && String.eq(target,"js")
        plan : Stage.Plan <- inspect(root,entry,tmp,store,incremental)
        planned : Nat <- Profile.mark(tick,"plan")
        src : Source <- sources(plan,root,tmp,Build.managed(mode),incremental)
        _ : Nat <- Profile.mark(planned,"sources")
        compile(src,cfg,cache,artifacts),_ => do IO<Unit>: return Unit{})

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> +mode <> entry <> out <> +target <> fresh <> store <> tmp <> artifacts <> Nil{}:
      do IO<Unit>:
        path : String <- Host.canonical_path(entry)
        +cfg : Build.Config = Build.Config{root,path,out,mode,target,String.eq(fresh,"1"),store}
        cache : Build.Cache <- Lex.select(IO(Build.Cache),Build.compiling(mode) && String.eq(target,"native"),_ => Build.cache(cfg),
          _ => do IO<Build.Cache>: return Build.Cache{"","","","",""})
        execute(cfg,cache,tmp,artifacts)
    case _: IO.die(Unit,2,"Expected compiler inputs")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
