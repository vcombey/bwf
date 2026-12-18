import Base
import ./Analysis.bend as Analysis
import ./Owner.bend as Owner
import ../Metadata.bend as Db
import ../Probe.bend as Probe
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Hash.bend as Hash
import ../../libs/json/Json.bend as Json

def includes(+text: String, parts: List<&2, String>, +path: String) -> Bool:
  match parts:
    case Nil{}: True{}
    case head <> tail: String.contains(text, Probe.replace(head, "ENTRY", path)) && includes(text, tail, path)

def rejected(result: U32 & (String & String), +expected: List<&2, String>, path: String) -> IO(Unit):
  (code, (out, err)) = result
  +text = out ++ err
  Probe.expect(U32.is_ne(code, 0) && includes(text, expected, path), "Missing expected diagnostic " ++ String.join(expected, ", ") ++ ": " ++ text)

def check_result(errors: List<&2, String>, result: U32 & (String & String), path: String) -> IO(Unit):
  match errors:
    case Nil{}:
      (code, (out, err)) = result
      Probe.expect(U32.is_eq(code, 0), "Expected query to compile: " ++ out ++ err)
    case expected: rejected(result, expected, path)

def diagnostic(test: Json.Json, +cli: String, +entry: String, fixtures: String) -> IO(Unit):
  match test:
    case Json.Arr{Json.Str{template} <> Json.Str{sql} <> Json.Arr{errors} <> Nil{}}:
      do IO<Unit>:
        source : String <- Host.read(fixtures ++ "/" ++ template ++ ".bend.in")
        Host.write(entry, Probe.replace(source, "QUERY", sql))
        result : U32 & (String & String) <- Probe.command(cli, ["check", "--entry", entry], "")
        check_result(Doc.strings(errors), result, entry)
    case _: IO.die(Unit, 1, "Invalid diagnostic fixture")

def diagnostics(lines: List<&2, String>, +cli: String, +entry: String, +fixtures: String) -> IO(Unit):
  match lines:
    case Nil{}: IO.print("PASS TypedSQL reports SQL, parameter and record errors at the authored source")
    case head <> rest:
      do IO<Unit>:
        test : Json.Json <- Probe.parse(Json.parse(head))
        diagnostic(test, cli, entry, fixtures)
        diagnostics(rest, cli, entry, fixtures)

def invoke(url: String, runner: String, dir: String, extra: List<String>) -> IO(U32 & (String & String)):
  Probe.command("env", ("DATABASE_URL=" ++ url) <> runner <> dir <> extra, "")

def sql_value(db: Db.Database, +sql: String, want: String) -> IO(Unit):
  do IO<Unit>:
    rows : Json.Json <- Db.execute(db, sql)
    Probe.expect(String.eq(Db.cell(rows), want), sql)

def migrations(+db: Db.Database, +runner: String, +dir: String) -> IO(Unit):
  Db.Database{_, +url} = db
  +first = dir ++ "/010_l'été.sql"
  +second = dir ++ "/011_after.sql"
  +sql : String = "create table bend_migration_test(value text);\ninsert into bend_migration_test values ('été');\n"
  +absent : String = "select to_regclass('bend_migration_test') is null"
  do IO<Unit>:
    Host.command("mkdir", [dir])
    Host.write(first, Probe.replace(sql, "\n", "\r\n"))
    Host.write(second, "insert into missing_migration_table values (1);")
    result : U32 & (String & String) <- invoke(url, runner, dir, [])
    rejected(result, ["42P01"], "")
    sql_value(db, absent, "t")
    Host.write(second, "insert into bend_migration_test values ('second');")
    mismatch : U32 & (String & String) <- invoke(url, runner, dir, [dir])
    rejected(mismatch, ["Refusing to migrate"], "")
    sql_value(db, absent, "t")
    applied : U32 & (String & String) <- invoke(url, runner, dir, [])
    _ : String <- Host.process_result(applied)
    hash : String <- Hash.digest(sql, 64n)
    sql_value(db, "select sha256 from bwf_migrations where name = '010_l''été.sql'", hash)
    Host.write(first, sql)
    again : U32 & (String & String) <- invoke(url, runner, dir, [])
    out : String <- Host.process_result(again)
    Probe.expect(String.is_empty(out), "Unchanged migration ran twice")
    sql_value(db, "select count(*) from bend_migration_test", "2")
    Host.write(first, sql ++ "-- edit")
    changed : U32 & (String & String) <- invoke(url, runner, dir, [])
    rejected(changed, ["Applied migration changed"], "")
    file : File <- IO.try(File, File.open(first, "w"))
    bytes : File & Result<&1, &1, U32 & String, Unit> <- File.write_bytes(file, [45, 45, 32, 255])
    Host.write_contents(bytes)
    invalid : U32 & (String & String) <- invoke(url, runner, dir, [])
    rejected(invalid, ["Invalid UTF-8"], "")
    IO.print("PASS migration checksums, order, rollback, UTF-8 and directory identity")

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> +scratch <> +tool <> binaries <> Nil{}:
      +fixtures = root ++ "/tests/TypedSqlChecks"
      do IO<Unit>:
        checks : String <- Host.read(fixtures ++ "/diagnostics.jsonl")
        diagnostics(String.lines(String.trim(checks)), root ++ "/scripts/bwf", scratch ++ "/Check.bend", fixtures)
        +db : Db.Database <- Owner.address(tool)
        cases : String <- Host.read(fixtures ++ "/analysis.jsonl")
        Analysis.frozen(db, cases)
        migrations(db, root ++ "/scripts/bwf-migrate", scratch ++ "/migration-probe")
        Owner.check(tool, scratch, binaries)
    case _: IO.die(Unit, 1, "Expected project, scratch directory, metadata tool and PostgreSQL tools")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
