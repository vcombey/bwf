import Base
import ../Tooling/SourceText.bend as SourceText

import ../SqlMetadata/Postgres.bend as Pg

def command(sql: String) -> IO(Unit):
  do IO<Unit>:
    _ : String <- IO.try(String, Pg.first_cell(sql, []))
    return Unit{}

def verify_digest(name: String, same: Bool) -> IO(Unit):
  match same:
    case True{}:
      do IO<Unit>:
        return Unit{}
    case False{}: IO.die(Unit, 1, "Applied migration changed: " ++ name)

def apply_file(+name: String, source: String, +digest: String, previous: String) -> IO(Unit):
  match previous:
    case SNil{}:
      do IO<Unit>:
        command(source)
        _ : String <- IO.try(String, Pg.first_cell("insert into bwf_migrations(name, sha256) values ($1, $2)", [Some{name}, Some{digest}]))
        IO.print("Applied " ++ name)
    case SCon{_, rest}: verify_digest(name, String.eq(rest, digest))

def apply_all(files: List<&2, String>, +directory: String) -> IO(Unit):
  match files:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case +name <> rest:
      do IO<Unit>:
        +source : String <- SourceText.read(directory ++ "/" ++ name, "Invalid UTF-8 in migration file")
        digest : String <- IO.try(String, Pg.first_cell("select pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to($1, 'UTF8')), 'hex')", [Some{source}]))
        previous : String <- IO.try(String, Pg.first_cell("select '=' || sha256 from bwf_migrations where name = $1", [Some{name}]))
        apply_file(name, source, digest, previous)
        apply_all(rest, directory)

def refresh(path: String) -> IO(Unit):
  match path:
    case SNil{}:
      do IO<Unit>:
        return Unit{}
    case SCon{head, tail}:
      do IO<Unit>:
        sql : String <- SourceText.read(SCon{head, tail}, "Invalid UTF-8 in refresh triggers")
        command(sql)

def initialize(fresh: String, path: String) -> IO(Unit):
  match fresh path:
    case "t" SCon{head, tail}:
      do IO<Unit>:
        sql : String <- SourceText.read(SCon{head, tail}, "Invalid UTF-8 in Fixtures.sql")
        IO.try(Unit, Pg.load_fixtures(sql))
        IO.print("Loaded Fixtures.sql")
    case _ _: do IO<Unit>: return Unit{}

def migrate(files: List<&2, String>, directory: String, correct: Bool, triggers: String, fixtures: String) -> IO(Unit):
  match correct:
    case False{}: IO.die(Unit, 1, "Refusing to migrate a database outside the expected data directory")
    case True{}:
      do IO<Unit>:
        command("begin")
        command("select pg_advisory_xact_lock(728419321)")
        fresh : String <- IO.try(String, Pg.first_cell("select to_regclass('bwf_migrations') is null", []))
        command("create table if not exists bwf_migrations(name text primary key, sha256 text not null)")
        apply_all(files, directory)
        initialize(fresh, fixtures)
        refresh(triggers)
        command("commit")

def directory_entries(directory: String) -> IO(Result<&1, &1, U32 & String, List<&2, String>>):
  import "./directory.c"

def same_directory(a: String, b: String) -> IO(Bool):
  import "./directory.c"

def check_directory(expected: String) -> IO(Bool):
  match expected:
    case SNil{}:
      do IO<Bool>:
        return True{}
    case SCon{c, rest}:
      do IO<Bool>:
        actual : String <- IO.try(String, Pg.first_cell("show data_directory", []))
        same_directory(actual, SCon{c, rest})

def sql_file(name: String) -> Bool:
  String.ends_with(name, ".sql")

def connect(+directory: String, expected: String, triggers: String, fixtures: String) -> IO(Unit):
  do IO<Unit>:
    names : List<&2, String> <- IO.try(List<&2, String>, directory_entries(directory))
    _ : U32 <- IO.try(U32, Pg.open_connection())
    command("set statement_timeout = '10s'")
    correct : Bool <- check_directory(expected)
    migrate(List.sort(~String, ~String.is_le, List.filter(~String, ~sql_file, names)), directory, correct, triggers, fixtures)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> directory <> expected <> Nil{}: connect(directory, expected, "", "")
    case _ <> directory <> expected <> triggers <> Nil{}: connect(directory, expected, triggers, "")
    case _ <> directory <> expected <> triggers <> fixtures <> Nil{}: connect(directory, expected, triggers, fixtures)
    case _: IO.die(Unit, 1, "Expected migration directory and expected PostgreSQL data directory, with an optional refresh trigger script")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
