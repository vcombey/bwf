import Base
import ./Analysis.bend as Analysis
import ../Probe.bend as Probe
import ../Metadata.bend as Db
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/json/Json.bend as Json

def reply() -> IO(Json.Json):
  do IO<Json.Json>:
    Host.write("/dev/fd/3", "connect\n")
    stream : File <- IO.try(File, File.open("/dev/fd/4", "r"))
    result : File & Result<&1, &1, U32 & String, String> <- File.read_line(stream, 1048576)
    line : String <- Host.read_contents(result)
    Probe.parse(Json.parse(line))

def address(tool: String) -> IO(Db.Database):
  do IO<Db.Database>:
    +row : Json.Json <- reply()
    +url : String = Doc.text(Analysis.item(row, 0n))
    Probe.expect(Bool.not(String.is_empty(url)), "Could not prepare build database: " ++ Doc.text(Analysis.item(row, 2n)))
    return Db.Database{tool, url}

def directory(db: Db.Database) -> IO(String):
  do IO<String>:
    rows : Json.Json <- Db.execute(db, "show data_directory")
    return Db.cell(rows)

def removed(path: String) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- Probe.command("test", ["!", "-e", path], "")
    _ : String <- Host.process_result(result)
    return Unit{}

def type_oid(db: Db.Database, sql: String, +oid: String) -> IO(Unit):
  do IO<Unit>:
    desc : Json.Json <- Db.describe(db, sql, Json.Arr{[]})
    actual : Json.Json = Analysis.item(Analysis.item(Analysis.item(desc, 1n), 0n), 1n)
    Probe.expect(String.eq(oid, Result.default(&2, &2, String, String, Json.render(actual), "")), "Unexpected result OID " ++ oid)

def check(+tool: String, +scratch: String, binaries: String) -> IO(Unit):
  +migration = scratch ++ "/migrations/991_measurements.sql"
  do IO<Unit>:
    Host.write(migration, "create table measurements(value int);")
    +db : Db.Database <- address(tool)
    +first : String <- directory(db)
    _ : Json.Json <- Db.execute(db, "create temporary table session_state(id int)")
    +same : Db.Database <- address(tool)
    reused : String <- directory(same)
    temp : Json.Json <- Db.execute(same, "select to_regclass('pg_temp.session_state') is null")
    Probe.expect(String.eq(first, reused) && String.eq(Db.cell(temp), "t"), "Expected a fresh connection to the same cluster")
    type_oid(same, "select value from measurements", "23")
    Host.write(migration, "create table measurements(value text);")
    +changed : Db.Database <- address(tool)
    second : String <- directory(changed)
    Probe.expect(Bool.not(String.eq(first, second)), "Schema edit reused the old cluster")
    removed(first)
    type_oid(changed, "select value from measurements", "25")
    Host.command("rm", ["--", migration])
    empty : Db.Database <- address(tool)
    missing : Json.Json <- Db.execute(empty, "select to_regclass('measurements') is null")
    Probe.expect(String.eq(Db.cell(missing), "t"), "Deleted migration survived")
    Host.write(migration, "create table incomplete(")
    bad : Json.Json <- reply()
    Probe.expect(String.contains(Doc.text(Analysis.item(bad, 2n)), "42601"), "Expected migration syntax error")
    Host.write(migration, "create table recovered(id int);")
    +fixed : Db.Database <- address(tool)
    type_oid(fixed, "select id from recovered", "23")
    +path : String <- directory(fixed)
    Host.command(binaries ++ "/pg_ctl", ["-D", path, "-m", "fast", "-w", "stop"])
    +again : Db.Database <- address(tool)
    +last : String <- directory(again)
    Probe.expect(Bool.not(String.eq(last, path)), "The stopped database was reused")
    removed(path)
    type_oid(again, "select id from recovered", "23")
    Host.write(scratch ++ "/last-cluster", last)
    IO.print("PASS build database reuse, fresh sessions, invalidation, rollback and recovery")
