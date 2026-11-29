import Base
import ./Lifecycle.bend as Life
import ../../scripts/Tooling/Hash.bend as Hash
import ../Metadata.bend as Db
import ../Probe.bend as Probe
import ../../scripts/Driver/Database.bend as Owner
import ../../scripts/Tooling/Binary.bend as Binary
import ../../scripts/Tooling/Channel.bend as Channel
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonFile.bend as JF
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

type Counts is Data:
  Counts{passed: Nat, gaps: Nat, failures: Nat}

def plus(left: Counts, right: Counts) -> Counts:
  Counts{p,g,f} = left
  Counts{dp,dg,df} = right
  Counts{Nat.add(p,dp),Nat.add(g,dg),Nat.add(f,df)}

def counts(p: Maybe<&2,Nat>, g: Maybe<&2,Nat>, f: Maybe<&2,Nat>) -> Counts:
  match p g f:
    case Some{x} Some{y} Some{z}: Counts{x,y,z}
    case _ _ _: Counts{0n,0n,1n}

def result(words: List<&2,String>) -> Counts:
  match words:
    case "RESULT" <> p <> g <> f <> Nil{}: counts(Nat.read(p),Nat.read(g),Nat.read(f))
    case _: Counts{0n,0n,1n}

def report(lines: List<&2,String>, +group: String) -> IO(Counts):
  match lines:
    case line <> Nil{}:
      do IO<Counts>:
        return result(String.split(line,' '))
    case line <> tail:
      do IO<Counts>:
        IO.print(line)
        report(tail,group)
    case Nil{}:
      do IO<Counts>:
        IO.print("FAIL " ++ group ++ ": missing test result")
        return Counts{0n,0n,1n}

def group_result(response: U32 & (String & String), +group: String) -> IO(Counts):
  match response:
    case (0,(out,_)): report(String.lines(String.trim_end(out)),group)
    case (_,(out,err)):
      do IO<Counts>:
        IO.print("FAIL " ++ group ++ "\n" ++ out ++ err)
        return Counts{0n,0n,1n}

type Config is Data:
  Config{program: String, queries: String, root: String, tmp: String, tool: String}

def url(db: Db.Database) -> String:
  Db.Database{_,address} = db
  address

def groups(xs: List<&2,String>, +fixtures: Bool, +build: Db.Database, +runtime: Db.Database, +config: Config, total: Counts) -> IO(Counts):
  match xs:
    case Nil{}:
      do IO<Counts>:
        return total
    case +group <> rest:
      Config{program,queries,root,tmp,tool} = config
      +flags : List<&2,String> = [root,tmp,group,tool]
      args : List<String> = ("BWF_FIXTURE_BUILD_URL=" ++ url(build)) <> ("DATABASE_URL=" ++ url(runtime)) <> "PGTZ=UTC" <> Lex.select(String,fixtures,_ => program,_ => queries) <>
        Hash.argv(Lex.select(List<&2,String>,fixtures,_ => "fixture" <> flags,_ => flags))
      do IO<Counts>:
        output : U32 & (String & String) <- Probe.command("env",args,"")
        current : Counts <- group_result(output,group)
        groups(rest,fixtures,build,runtime,config,plus(total,current))

def assertions(+cfg: Config, +build: Db.Database, runtime: Db.Database) -> IO(Counts):
  do IO<Counts>:
    queries : Counts <- groups(["compile","analysis","extra","runtime"],False{},build,build,cfg,Counts{0n,0n,0n})
    probes : Counts <- groups(["Adapter","Sessions","Savepoints"],True{},build,build,cfg,queries)
    groups(["Codecs"],True{},build,runtime,cfg,probes)

def summary(count: Counts, architecture: Nat, parity: Bool) -> IO(Unit):
  Counts{+p,+g,+f} = count
  do IO<Unit>:
    IO.print("IHP TypedSQL port: " ++ Nat.show(p) ++ " pass, " ++ Nat.show(g) ++ " feature gaps, " ++ Nat.show(architecture) ++
      " architecture-specific cases, " ++ Nat.show(f) ++ " failures")
    Lex.select(IO(Unit),Nat.is_gt(f,0n) || parity && Nat.is_gt(g,0n),_ => IO.exit(1),_ => do IO<Unit>: return Unit{})

def platform(xs: List<&2,Json.Json>, count: Counts, architecture: Nat, +parity: Bool) -> IO(Unit):
  match xs:
    case Nil{}: summary(count,architecture,parity)
    case +row <> rest:
      +reason = Doc.text(Doc.get(row,"architecture"))
      +gap = String.is_empty(reason)
      detail = Lex.select(String,gap,_ => Doc.text(Doc.get(row,"gap")),_ => reason)
      label = Lex.select(String,gap,_ => "GAP ",_ => "ARCHITECTURE ")
      do IO<Unit>:
        IO.print(label ++ Doc.text(Doc.get(row,"source")) ++ " " ++ Doc.text(Doc.get(row,"name")) ++ " | " ++ detail)
        platform(rest,plus(count,Counts{0n,Lex.select(Nat,gap,_ => 1n,_ => 0n),0n}),Nat.add(architecture,Lex.select(Nat,gap,_ => 0n,_ => 1n)),parity)

def pair(first: Channel.Channel, second: Channel.Channel, +config: Config, schema: String) -> IO(Counts):
  Config{_,_,_,_,+tool} = config
  do IO<Counts>:
    x : Channel.Channel & String <- Channel.read(first)
    y : Channel.Channel & String <- Channel.read(second)
    addr_a : Channel.Channel & String <- Owner.connected(x)
    addr_b : Channel.Channel & String <- Owner.connected(y)
    a : Life.Cluster <- Life.cluster(addr_a,tool)
    b : Life.Cluster <- Life.cluster(addr_b,tool)
    Life.simultaneous(Counts,a,b,schema,db => runtime => assertions(config,db,runtime))

def hold(+root: String, marker: String, tool: String) -> IO(Unit):
  do IO<Unit>:
    cfg : Owner.Config <- Owner.config(root,root ++ "/examples/canonical/Migrations")
    cluster : Life.Cluster <- Life.open(cfg,tool)
    Life.hold_cluster(cluster,marker)

def supervisor(config: Owner.Config) -> String:
  Owner.Config{program,_,_,_} = config
  program

def run(+program: String, +root: String, tmp: String, parity: Bool) -> IO(Unit):
  do IO<Unit>:
    +dir : String <- Host.canonical_path(tmp)
    +owner : Owner.Config <- Owner.config(root,root ++ "/examples/canonical/Migrations")
    +tool : String <- Binary.path(root,"SqlMetadata")
    schema : String <- Host.read(root ++ "/tests/fixtures/ihp_typed_sql/schema.sql")
    first : Channel.Channel <- Owner.spawn(owner)
    second : Channel.Channel <- Owner.spawn(owner)
    a : Channel.Channel <- Channel.send(first,"connect")
    b : Channel.Channel <- Channel.send(second,"connect")
    queries : String <- Binary.path(root,"IhpSql")
    counts : Counts <- pair(a,b,Config{program,queries,root,dir,tool},schema)
    fresh : Life.Cluster <- Life.open(owner,tool)
    Life.fresh(fresh)
    IO.print("PASS concurrent private build databases and fresh schema after cleanup")
    Life.crashed(program,root,dir,tool)
    Life.interrupted(supervisor(owner),dir)
    IO.print("PASS build database cleanup after compiler death and interrupted initialization")
    rest : Json.Json <- JF.read(root ++ "/tests/fixtures/ihp_typed_sql/platform.json")
    platform(Doc.items(rest),plus(counts,Counts{4n,0n,0n}),0n,parity)
