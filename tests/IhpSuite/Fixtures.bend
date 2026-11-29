import Base
import ../Metadata.bend as Db
import ../Probe.bend as Probe
import ../../scripts/Tooling/Hash.bend as Hash
import ../../scripts/Driver/Staging.bend as Stage
import ../../scripts/Tooling/Channel.bend as Channel
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Check is Data:
  Check{entry: String, expected: List<&2,String>}

def checks(group: String) -> List<&2,Check>:
  match group:
    case "Adapter": [Check{"main",["PASS 80000 PostgreSQL rows","PASS PostgreSQL batch rollback and subsequent query","PASS 1 MiB bytea"]}]
    case "Sessions": [Check{"transaction_probe",["PASS dependent typed statements in one transaction","PASS rollback reuses the same PostgreSQL backend"]},
      Check{"preparation_probe",["PASS server-prepared statement reused with new parameters"]},
      Check{"pipeline_probe",["PASS typed pipeline returns heterogeneous results in order","PASS failed pipeline drains, rolls back and reuses the same backend"]},
      Check{"cancellation_probe",["PASS active cancellation rolls back writes and leaves the pool usable"]},
      Check{"capacity_probe",["PASS concurrent callers wait for the only pooled connection"]}]
    case "Savepoints": [Check{"recovery_probe",["PASS savepoint rolls back a failed SQL statement and preserves the outer transaction"]},
      Check{"deep_probe",["PASS nested savepoints isolate failures at three levels"]},
      Check{"propagation_probe",["PASS outer rollback includes previously released savepoints"]},
      Check{"swallowed_probe",["PASS a swallowed SQL error still rolls back its savepoint and returns failure"]},
      Check{"nested_cancel_probe",["PASS cancellation inside a savepoint rolls back the outer transaction and the pool recovers"]}]
    case "Codecs": [Check{"array_probe",["PASS array values and NULL roundtrip"]},Check{"enum_probe",["PASS named enum array across databases"]},
      Check{"affected_probe",["PASS affected rows"]}]
    case _: []

def arms(xs: List<&2,Check>) -> String:
  match xs:
    case Nil{}: "    case _: IO.die(Unit, 1, \"Unknown fixture\")\n"
    case Check{+name,_} <> rest: "    case " ++ String.quote(name) ++ ": Test." ++ name ++ "()\n" ++ arms(rest)

def staged(result: Stage.Plan, root: String, tmp: String, url: String) -> IO(String):
  match result:
    case Stage.Staged{entry,True{},False{}}:
      do IO<String>:
        _ : Json.Json <- Stage.materialize(root,tmp,url)
        return entry
    case _: IO.die(String,1,"Expected a TypedSQL fixture")

def checked(+program: String, args: List<String>) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- Probe.command(program,args,"")
    _ : String <- Host.process_result(result)
    return Unit{}

def compile(+root: String, +tmp: String, +group: String, url: String, +js: Bool) -> IO(String):
  +dir = tmp ++ "/" ++ group
  +fixture = root ++ "/tests/fixtures/ihp_typed_sql/" ++ group ++ ".bend"
  +out = dir ++ Text.choose(String,js,"/probe.js","/probe")
  app = "import Base\nimport ./" ++ group ++ ".bend as Test\n\ndef probe(name: String) -> IO(Unit):\n  match name:\n" ++ arms(checks(group)) ++
    "\ndef main() -> IO(Unit):\n  do IO<Unit>:\n    result : Result<&1, &1, U32 & String, String> <- IO.get_env(\"BWF_IHP_PROBE\")\n    name : String <- IO.pass(String, result)\n    probe(name)\n"
  do IO<String>:
    Host.command("mkdir",["-p",dir])
    plan : Stage.Plan <- Stage.inspect(root,fixture,dir,True{},"")
    file : String <- staged(plan,root,dir,url)
    +source : String = Host.parent(file) ++ "/Probe.bend"
    Host.write(source,app)
    Lex.select(IO(Unit),js,_ =>
      do IO<Unit>:
        pinned : String <- Host.run(root ++ "/scripts/install-bend",[root])
        compiler : String <- Host.run(root ++ "/scripts/bend-tool",["Dialect","bun-base",String.trim(pinned),"2.0.40"])
        checked(String.trim(compiler),[source,"-o",dir ++ "/emitted.js"])
        checked(root ++ "/scripts/bend-tool",["JsBuild",root,dir ++ "/emitted.js",out]),_ => checked(root ++ "/.bwf/toolchains/2.0.40/bin/bend",[source,"-o",out]))
    return out

def active(db: Db.Database) -> IO(Bool):
  do IO<Bool>:
    rows : Json.Json <- Db.execute(db,"select count(*) from pg_stat_activity where wait_event = 'PgSleep'")
    return Bool.not(String.eq(Db.cell(rows),"0"))

@unsafe
def observe(+db: Db.Database, +deadline: Nat) -> IO(Unit):
  do IO<Unit>:
    running : Bool <- active(db)
    Lex.select(IO(Unit),running,_ => do IO<Unit>: return Unit{},_ =>
      do IO<Unit>:
        now : Nat <- IO.now()
        Probe.expect(Nat.is_lt(now,deadline),"The query never became active before cancellation")
        IO.sleep(20)
        observe(db,deadline))

def consume(read: Channel.Channel & String, +db: Db.Database, expected: String) -> IO(Unit):
  (worker,+line) = read
  do IO<Unit>:
    Channel.close(worker)
    Probe.expect(String.eq(String.trim_end(line),expected),"Unexpected cancellation result: " ++ line)
    remaining : Bool <- active(db)
    Probe.expect(Bool.not(remaining),"The cancelled backend is still running the query")

def cancel(args: List<String>, +db: Db.Database, expected: String) -> IO(Unit):
  do IO<Unit>:
    worker : Channel.Channel <- Channel.spawn("env" <> args)
    start : Nat <- IO.now()
    observe(db,Nat.add(start,7000n))
    read : Channel.Channel & String <- Channel.read(worker)
    consume(read,db,expected)

def compare(args: List<String>, +expected: String) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String),Process.run("env",args,"",16777216,30000))
    +out : String <- Host.process_result(result)
    Probe.expect(String.eq(out,expected ++ "\n"),"Unexpected fixture output: " ++ out)

def run_checks(xs: List<&2,Check>, +group: String, +target: String, +db: Db.Database, +js: Bool) -> IO(Nat):
  match xs:
    case Nil{}:
      do IO<Nat>:
        return 0n
    case Check{+name,+lines} <> rest:
      Db.Database{_,url} = db
      +args : List<&2,String> = ("DATABASE_URL=" ++ url) <> ("BWF_IHP_PROBE=" ++ name) <> "PGTZ=UTC" <> Text.choose(List<&2,String>,js,["bun",target],[target])
      +expected = String.join(lines,"\n")
      do IO<Nat>:
        _ : Json.Json <- Lex.select(IO(Json.Json),String.eq(group,"Savepoints"),_ => Db.execute(db,"truncate typed_sql_port_savepoints"),_ => do IO<Json.Json>: return Json.Null{})
        Lex.select(IO(Unit),String.eq(name,"cancellation_probe"),_ => cancel(Hash.argv(args),db,expected),_ => compare(Hash.argv(args),expected))
        IO.print(expected)
        count : Nat <- run_checks(rest,group,target,db,js)
        return Nat.add(count,List.length(&2,String,lines))

def run(+root: String, +tmp: String, +group: String, +build_url: String, db: Db.Database) -> IO(Nat):
  do IO<Nat>:
    backend : String <- Host.environment("BWF_TEST_TARGET","native")
    +js : Bool = String.eq(backend,"js")
    program : String <- compile(root,tmp,group,build_url,js)
    run_checks(checks(group),group,program,db,js)
