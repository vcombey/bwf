import Base
import ./Cluster.bend as Cluster
import ./Migrations.bend as Migrations
import ../Tooling/Host.bend as Host
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Project.bend as Project
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type MigrationSource is Data:
  Directory{path: String}
  Application{framework: String}

type Config is Data:
  Config{binaries: String, migrations: MigrationSource, runner: String}

type State is Data:
  Empty{}
  Active{snapshot: Migrations.Snapshot, directory: String}

def url(path: String) -> String:
  "postgresql:///postgres?host=" ++ Text.encode(path) ++ "&port=55492&connect_timeout=3"

def response(address: String, output: String, error: String) -> IO(Unit):
  JsonIO.write(Json.Arr{[Json.Str{address}, Json.Str{output}, Json.Str{error}]})

@unsafe
def migrated(result: U32 & (String & String), state: State, config: Config, address: String) -> IO(Unit):
  match result:
    case (0, (out, _)):
      do IO<Unit>:
        response(address, out, "")
        session(config, state)
    case (_, (out, errors)):
      do IO<Unit>:
        Cluster.release()
        response("", out, errors)
        session(config, Empty{})

def migrate(+state_dir: String, +sources: Migrations.Snapshot, +config: Config) -> IO(Unit):
  Config{_, _, runner} = config
  +address = url(state_dir)
  +dir = state_dir ++ "/migrations"
  do IO<Unit>:
    Host.command("mkdir", [dir])
    Migrations.write(sources, dir)
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("env",
      ["DATABASE_URL=" ++ address, runner, dir, state_dir ++ "/postgres"], "", 16777216, 600000))
    migrated(result, Active{sources, state_dir}, config, address)

def replace(+config: Config, sources: Migrations.Snapshot) -> IO(Unit):
  Config{binaries, _, _} = config
  do IO<Unit>:
    Cluster.release()
    +directory : String <- IO.try(String, Cluster.private_directory())
    ready : Bool <- Cluster.supervise(binaries, directory)
    Cluster.when(Unit, ready, _ => migrate(directory, sources, config), _ => Cluster.stop())

@unsafe
def connected(reuse: Bool, directory: String, state: State, config: Config, sources: Migrations.Snapshot) -> IO(Unit):
  match reuse:
    case True{}:
      do IO<Unit>:
        response(url(directory), "", "")
        session(config, state)
    case False{}: replace(config, sources)

def connect(state: State, +config: Config, +sources: Migrations.Snapshot, force: Bool) -> IO(Unit):
  match state:
    case Empty{}: replace(config, sources)
    case Active{+prior, +directory}:
      do IO<Unit>:
        status : Maybe<U32> <- Cluster.child_status()
        connected(Bool.not(force || Maybe.is_some(&1, U32, status)) && Migrations.equal(prior, sources), directory, state, config, sources)

def migration_path(source: MigrationSource) -> IO(String):
  match source:
    case Directory{path}:
      do IO<String>:
        return path
    case Application{framework}: Project.migrations(framework)

def next(line: File & Result<&1, &1, U32 & String, String>, +config: Config, state: State) -> IO(Unit):
  match line:
    case (file, Done{SNil{}}): File.close(file)
    case (file, Done{request}):
      Config{_, migrations, _} = config
      do IO<Unit>:
        File.close(file)
        path : String <- migration_path(migrations)
        sources : Migrations.Snapshot <- Migrations.snapshot(path)
        connect(state, config, sources, String.eq(String.trim(request), "reset"))
    case (file, Fail{(code, error)}):
      do IO<Unit>:
        File.close(file)
        IO.die(Unit, code, error)

def session(config: Config, state: State) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open("/dev/stdin", "r"))
    line : File & Result<&1, &1, U32 & String, String> <- File.read_line(file, 128)
    next(line, config, state)

def open(binaries: String, migrations: String, runner: String) -> IO(Unit):
  session(Config{binaries, Directory{migrations}, runner}, Empty{})

def open_project(binaries: String, framework: String, runner: String) -> IO(Unit):
  session(Config{binaries, Application{framework}, runner}, Empty{})
