import Base
import ../Tooling/Profile.bend as Profile
import ./Bridge.bend as Bridge
import ../Tooling/Checker.bend as Checker
import ../Tooling/Hash.bend as Hash
import ../Tooling/Process.bend as Child
import ../Tooling/Binary.bend as Binary
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Config is Data:
  Config{root: String, entry: String, output: String, mode: String, target: String, fresh: Bool, store: String}

def args(mode: String, file: String, output: String) -> List<&2,String>:
  match mode:
    case "reference-check": [file,"--check-only"]
    case "interpret": [file]
    case _: [file,"-o",output]

def parameters(xs: List<&2,Json.Json>, +n: Nat) -> String:
  match xs:
    case Json.Str{position} <> rest: position ++ ": Bend expression for SQL parameter $" ++ Nat.show(n) ++ "\n" ++ parameters(rest,Nat.add(n,1n))
    case _: ""

def diagnostics(xs: Doc.Fields, +log: String) -> String:
  match xs:
    case (key,Json.Arr{Json.Str{block} <> Json.Arr{ps} <> Nil{}}) <> rest:
      Lex.select(String,String.contains(log,key ++ "("),_ => block ++ ": SQL block\n" ++ parameters(ps,1n),_ => "") ++ diagnostics(rest,log)
    case _: ""

def fields(value: Json.Json) -> Doc.Fields:
  match value:
    case Json.Obj{xs}: xs
    case _: []

def output(+code: U32, +out: String, +err: String, locations: Json.Json) -> IO(Unit):
  Lex.select(IO(Unit),U32.is_eq(code,0),_ =>
    do IO<Unit>:
      IO.write(out)
      IO.write(err),_ => IO.die(Unit,code,out ++ err ++ diagnostics(fields(locations),out ++ err)))

def status(reply: U32 & (String & String), locations: Json.Json) -> IO(Unit):
  (code,(out,err)) = reply
  output(code,out,err,locations)

def managed(+mode: String) -> Bool:
  String.eq(mode,"development") || String.eq(mode,"cached-development")

def compiling(+mode: String) -> Bool:
  managed(mode) || String.eq(mode,"compile")

def emitted(reply: Json.Json, positions: Json.Json) -> IO(Unit):
  match reply:
    case Json.Str{SNil{}}:
      do IO<Unit>:
        return Unit{}
    case Json.Str{+error}: IO.die(Unit,1,error ++ "\n" ++ diagnostics(fields(positions),error))
    case _: IO.die(Unit,1,"Invalid development checker reply")

def command(+compiler: String, +argv: List<&2,String>, +locations: Json.Json) -> IO(Unit):
  Lex.select(IO(Unit),List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,fields(locations)),_ => Child.run(compiler <> Hash.argv(argv)),_ =>
    do IO<Unit>:
      reply : U32 & (String & String) <- IO.try(U32 & (String & String),Process.run(compiler,Hash.argv(argv),"",67108864,1800000))
      status(reply,locations))

def check(root: String, source: String, locations: Json.Json) -> IO(Unit):
  do IO<Unit>:
    argv : List<&2,String> <- Checker.arguments(root,True{})
    command("bun",List.append(&2,String,argv,[source]),locations)

def emit(+compiler: String, +mode: String, +file: String, +dest: String, +locations: Json.Json) -> IO(Unit):
  Lex.select(IO(Unit),String.eq(mode,"cached-development"),_ =>
    do IO<Unit>:
      reply : Json.Json <- Bridge.request(Json.Obj{[("entry",Json.Str{file}),("output",Json.Str{dest})]})
      emitted(reply,locations),_ =>
    command(compiler,args(mode,file,dest),locations))

def js(+root: String, +mode: String, source: String, +out: String, tmp: String, loc: Json.Json) -> IO(Unit):
  +target = tmp ++ Text.choose(String,String.ends_with(out,".mjs"),"/app.mjs","/app.js")
  do IO<Unit>:
    tick : Nat <- Profile.start()
    # A cached session has already resolved and loaded the compiler.
    compiler : String <- Lex.select(IO(String),String.eq(mode,"cached-development"),_ => do IO<String>: return "",_ =>
      Host.run(root ++ "/scripts/bend-tool",["Dialect","bun-base",root ++ "/.bwf/toolchains/2.0.41/bin/bend","2.0.41"]))
    dialect : Nat <- Profile.mark(tick,"bun_base")
    selected : String <- Host.environment("BWF_DEV_BEND",String.trim(compiler))
    emit(selected,mode,source,target,loc)
    emitted_at : Nat <- Profile.mark(dialect,"worker")
    Host.command(root ++ "/scripts/bend-tool",["JsBuild",root,target,out])
    _ : Nat <- Profile.mark(emitted_at,"bundle")
    return Unit{}

def maybe_output(reply: U32 & (String & String)) -> String:
  match reply:
    case (0,(out,_)): String.trim_end(out)
    case _: ""

def cached(bin: String, argv: List<String>) -> IO(String):
  do IO<String>:
    reply : Result<&1,&1,U32 & String,U32 & (String & String)> <- Process.run(bin,argv,"",67108864,120000)
    return maybe_output(Result.default(&1,&1,U32 & String,U32 & (String & String),reply,(1,("",""))))

type Cache is Data:
  Cache{tool: String, compiler: String, key: String, pg: String, journal_key: String}

def journal(+cfg: Config, +bin: String, +pg: String, +key: String) -> IO(String):
  Config{root,entry,_,_,_,_,_} = cfg
  Lex.select(IO(String),String.is_empty(pg) || String.is_empty(key),_ => do IO<String>: return "",_ => cached(bin,["journal",root,entry,pg,key]))

def dev_key(+bin: String, compiler: String, wrapper: String, +clang: String) -> IO(String):
  do IO<String>:
    +key : String <- cached("env",["-u","CC",bin,"tools",compiler])
    Lex.select(IO(String),String.is_empty(key),_ => do IO<String>: return "",_ =>
      do IO<String>:
        driver : String <- Hash.file(wrapper)
        actual : String <- Hash.file(clang)
        Hash.digest(String.join([key,driver,clang,actual],"\n"),64n))

def tools(+bin: String, +compiler: String, root: String, mode: String) -> IO(String):
  +wrapper = root ++ "/scripts/dev-cc"
  do IO<String>:
    cc : String <- Host.environment("CC","")
    +clang : String <- Host.environment("BWF_DEV_CLANG","")
    Lex.select(IO(String),managed(mode) && String.eq(cc,wrapper) && Bool.not(String.is_empty(clang)),
      _ => dev_key(bin,compiler,wrapper,clang),_ => cached(bin,["tools",compiler]))

def cache(+cfg: Config) -> IO(Cache):
  Config{+root,entry,_,mode,_,_,store} = cfg
  do IO<Cache>:
    +compiler : String <- Host.environment("BWF_DEV_BEND",root ++ "/.bwf/toolchains/2.0.41/bin/bend")
    +bin : String <- Binary.path(root,"NativeBuild")
    +key0 : String <- tools(bin,compiler,root,mode)
    +key : String = Text.choose(String,managed(mode) && Bool.not(String.is_empty(key0)),key0 ++ compiler,key0)
    +key2 : String = Lex.select(String,String.is_empty(key) || String.is_empty(store),_ => key,_ => key ++ ":bend-package")
    +pg : String <- Lex.select(IO(String),String.eq(entry,root ++ "/main.bend") && Bool.not(String.is_empty(key2) || managed(mode)),_ =>
      cached(root ++ "/scripts/bend-tool",["BuildPostgres","locate",""]),_ => do IO<String>: return "")
    before : String <- journal(cfg,bin,pg,key2)
    return Cache{bin,compiler,key2,pg,before}

def reuse(bin: String, +output: String, key: String, journal: String) -> IO(String):
  do IO<String>:
    +digest : String <- cached(bin,["reuse",output,key,journal])
    Lex.select(IO(Unit),String.is_empty(digest),_ => do IO<Unit>: return Unit{},_ => IO.print("Up to date: " ++ output))
    return digest

def unchanged(cfg: Config, original: Cache) -> IO(String):
  Cache{bin,_,key,pg,+prior} = original
  Lex.select(IO(String),String.is_empty(prior),_ => do IO<String>: return "",_ =>
    do IO<String>:
      now : String <- journal(cfg,bin,pg,key)
      return Text.choose(String,String.eq(now,prior),prior,""))

def publish(+cfg: Config, +cache: Cache, source: String, +key: String, +tmp: String, +pending: String, loc: Json.Json) -> IO(Unit):
  Config{_,_,+out,mode,_,fresh,_} = cfg
  Cache{+bin,compiler,_,_,+journal} = cache
  do IO<Unit>:
    +hash : String <- Lex.select(IO(String),fresh,_ => do IO<String>: return "",_ => reuse(bin,out,key,""))
    Lex.select(IO(Unit),String.is_empty(hash),_ =>
      do IO<Unit>:
        emit(compiler,mode,source,pending,loc)
        valid : String <- unchanged(cfg,cache)
        Host.command(bin,["publish",out,pending,key,valid]),_ =>
      Lex.select(IO(Unit),String.is_empty(journal),_ => do IO<Unit>: return Unit{},_ =>
        do IO<Unit>:
          valid : String <- unchanged(cfg,cache)
          Host.command(bin,["refresh",out,tmp,hash,key,valid])))

def symlink(result: U32 & (String & String)) -> Bool:
  match result:
    case (0,_): True{}
    case _: False{}

def native(+cfg: Config, +cache: Cache, +source: String, +stage: String, tmp: String, +pending: String, +loc: Json.Json) -> IO(Unit):
  Config{_,_,+out,mode,_,_,_} = cfg
  Cache{+bin,compiler,+toolchain,_,_} = cache
  do IO<Unit>:
    stat : U32 & (String & String) <- IO.try(U32 & (String & String),Process.run("test",["-L",out],"",1024,10000))
    +eligible : Bool = Bool.not(symlink(stat) || String.is_empty(stage) || String.is_empty(toolchain) || String.ends_with(out,".c") || String.ends_with(out,".js"))
    +key : String <- Lex.select(IO(String),eligible,_ => cached(bin,["stage",stage,source,toolchain]),_ => do IO<String>: return "")
    Lex.select(IO(Unit),String.is_empty(key),_ => emit(compiler,mode,source,out,loc),_ => publish(cfg,cache,source,key,tmp,pending,loc))
