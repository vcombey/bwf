import Base
import ../Metadata.bend as Db
import ../Probe.bend as Probe
import ../../scripts/Driver/Database.bend as Owner
import ../../scripts/Tooling/Channel.bend as Channel
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Process.bend as Child
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

type Cluster is Type:
  Cluster{control: Channel.Channel, db: Db.Database, path: String}

def cluster(reply: Channel.Channel & String, tool: String) -> IO(Cluster):
  (worker,url) = reply
  +db : Db.Database = Db.Database{tool,url}
  do IO<Cluster>:
    path : Json.Json <- Db.execute(db,"show data_directory")
    return Cluster{worker,db,Db.cell(path)}

def open(config: Owner.Config, tool: String) -> IO(Cluster):
  do IO<Cluster>:
    reply : Channel.Channel & String <- Owner.start(config)
    cluster(reply,tool)

def exists(result: U32 & (String & String)) -> Bool:
  match result:
    case (0,_): True{}
    case _: False{}

def test_dir(+path: String) -> IO(Bool):
  do IO<Bool>:
    result : U32 & (String & String) <- Probe.command("test",["-d",path],"")
    return exists(result)

@unsafe
def wait_dir(+path: String, +deadline: Nat) -> IO(Unit):
  do IO<Unit>:
    found : Bool <- test_dir(path)
    Lex.select(IO(Unit),found,_ =>
      do IO<Unit>:
        now : Nat <- IO.now()
        Probe.expect(Nat.is_lt(now,deadline),"Build database was left behind: " ++ path)
        IO.sleep(50)
        wait_dir(path,deadline),_ => do IO<Unit>: return Unit{})

def removed(path: String) -> IO(Unit):
  do IO<Unit>:
    start : Nat <- IO.now()
    wait_dir(path,Nat.add(start,12000n))

def close(cluster: Cluster) -> IO(Unit):
  Cluster{worker,_,path} = cluster
  do IO<Unit>:
    Channel.close(worker)
    removed(path)

def value(+db: Db.Database, sql: String, +expected: String) -> IO(Unit):
  do IO<Unit>:
    rows : Json.Json <- Db.execute(db,sql)
    Probe.expect(String.eq(Db.cell(rows),expected),"Unexpected database result: expected " ++ expected)

def simultaneous(-A: Type, first: Cluster, second: Cluster, +schema: String, build: Db.Database -> Db.Database -> IO(A)) -> IO(A):
  Cluster{control,+a,+dir_a} = first
  Cluster{other,+b,+dir_b} = second
  do IO<A>:
    Probe.expect(Bool.not(String.eq(dir_a,dir_b)),"Expected independent temporary clusters")
    _ : Json.Json <- Db.execute(a,"create table isolated_schema(value int); insert into isolated_schema values(1)")
    _ : Json.Json <- Db.execute(b,"create table isolated_schema(value int); insert into isolated_schema values(2)")
    value(a,"select value from isolated_schema","1")
    value(b,"select value from isolated_schema","2")
    _ : Json.Json <- Db.execute(a,schema)
    _ : Json.Json <- Db.execute(b,"create table advance_catalog_oid(id integer)")
    _ : Json.Json <- Db.execute(b,schema)
    +oid : String = "select 'typed_sql_test_mood'::regtype::oid"
    x : Json.Json <- Db.execute(a,oid)
    y : Json.Json <- Db.execute(b,oid)
    Probe.expect(Bool.not(String.eq(Db.cell(x),Db.cell(y))),"Expected independent enum OIDs")
    passed : A <- build(a,b)
    close(Cluster{other,b,dir_b})
    close(Cluster{control,a,dir_a})
    return passed

def fresh(cluster: Cluster) -> IO(Unit):
  Cluster{worker,+db,dir} = cluster
  do IO<Unit>:
    value(db,"select to_regclass('isolated_schema') is null","t")
    close(Cluster{worker,db,dir})

def hold_cluster(cluster: Cluster, marker: String) -> IO(Unit):
  Cluster{worker,_,+path} = cluster
  do IO<Unit>:
    Host.write(marker,path)
    IO.sleep(60000)
    Channel.close(worker)

@unsafe
def marker(+file: String, +deadline: Nat) -> IO(String):
  do IO<String>:
    ready : Bool <- Host.is_file(file)
    +path : String <- Lex.select(IO(String),ready,_ => Host.read(file),_ => do IO<String>: return "")
    Lex.select(IO(String),String.is_empty(path),_ =>
      do IO<String>:
        now : Nat <- IO.now()
        Probe.expect(Nat.is_lt(now,deadline),"Database owner timed out: " ++ file)
        IO.sleep(50)
        marker(file,deadline),_ => do IO<String>: return path)

def kill_owner(worker: Channel.Channel) -> IO(Unit):
  Channel.Channel{+pid,input,output} = worker
  do IO<Unit>:
    Host.command("kill",["-KILL",U32.show(pid)])
    File.close(input)
    File.close(output)
    killed : U32 <- IO.try(U32,Child.wait_child(pid))
    Probe.expect(U32.is_eq(killed,137),"Build owner did not die by SIGKILL")

def crashed(program: String, +root: String, +tmp: String, tool: String) -> IO(Unit):
  +file = tmp ++ "/owner-directory"
  do IO<Unit>:
    owner : Channel.Channel <- Channel.spawn([program,"hold",root,file,tool])
    start : Nat <- IO.now()
    +path : String <- marker(file,Nat.add(start,15000n))
    exists : Bool <- test_dir(path)
    Probe.expect(exists,"Compiler never owned a build database")
    kill_owner(owner)
    removed(path)

def interrupted(supervisor: String, +tmp: String) -> IO(Unit):
  +folder = tmp ++ "/binaries"
  +init = folder ++ "/initdb"
  +file = tmp ++ "/initializing"
  do IO<Unit>:
    Host.command("mkdir",["-p",folder])
    Host.write(init,"#!/bin/sh\nprintf '%s' \"$2\" > \"$BWF_TEST_MARKER\"\nexec sleep 30\n")
    Host.command("chmod",["700",init])
    worker : Channel.Channel <- Channel.spawn(["env","BWF_TEST_MARKER=" ++ file,supervisor,folder])
    start : Nat <- IO.now()
    +path : String <- marker(file,Nat.add(start,12000n))
    exists : Bool <- test_dir(Host.parent(path))
    Probe.expect(exists,"Partial build cluster was never created")
    Channel.close(worker)
    removed(Host.parent(path))
