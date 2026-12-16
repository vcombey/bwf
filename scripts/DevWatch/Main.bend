import Base
import ../Tooling/Clock.bend as Clock
import ../Tooling/Profile.bend as Profile
import ../Tooling/Host.bend as Host
import ./Snapshot.bend as Snapshot
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

type Project is Data:
  Project{root: String, entry: String, program: String, argument: String, output: U32, benchmark: Bool}

def Stamps() -> Data:
  List<&2, Snapshot.Stamp>

type Watch is Data:
  Watch{observed: Maybe<&2, Stamps>, served: Stamps, fresh: Bool, running: Bool}

def reserve_listener() -> IO(Result<&1, &1, U32 & String, Unit>):
  import "./server.c"

def restart_server(program: String, argument: String, output: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  import "./server.c"

def monitor_server() -> IO(U32):
  import "./server.c"

def wait_for_edit() -> IO(Unit):
  import "./server.c"

def read(project: Project) -> IO(Stamps):
  match project:
    case Project{root, entry, _, _, _, _}: Snapshot.read(root, entry)

def stylesheet(project: Project, changes: List<&2, String>) -> Bool:
  match project changes:
    case Project{root, _, _, _, _, _} file <> Nil{}: String.eq(file, root ++ "/tailwind/app.css")
    case _ _: False{}

def sql_file(path: String) -> Bool:
  String.ends_with(path, ".sql")

def equal(previous: Maybe<&2, Stamps>, +now: Stamps) -> Bool:
  match previous:
    case None{}: False{}
    case Some{before}: List.is_empty(&2, String, Snapshot.changes(before, now))

def answer(pair: File & Result<&1, &1, U32 & String, String>) -> IO(File & String):
  (input, reply) = pair
  do IO<File & String>:
    value : String <- IO.pass(String, reply)
    return (input, String.trim(value))

def request(input: File, command: String) -> IO(File & String):
  do IO<File & String>:
    IO.print(command)
    result : File & Result<&1, &1, U32 & String, String> <- File.read_line(input, 4096)
    answer(result)

def measured(reply: File & String, start: Nat, label: String) -> IO(File & String):
  do IO<File & String>:
    now : Nat <- Clock.microseconds()
    IO.print_err("BENCH " ++ label ++ " " ++ Nat.show(Nat.sub(now, start)))
    return reply

def phase(enabled: Bool, file: File, command: String, label: String) -> IO(File & String):
  match enabled:
    case False{}: request(file, command)
    case True{}:
      do IO<File & String>:
        start : Nat <- Clock.microseconds()
        reply : File & String <- request(file, command)
        measured(reply, start, label)

def benchmark(project: Project) -> Bool:
  Project{_, _, _, _, _, enabled} = project
  enabled

def start(project: Project) -> IO(Unit):
  match project:
    case Project{_, _, program, +arg, fd, enabled}:
      do IO<Unit>:
        tick : Nat <- Profile.enabled(enabled)
        IO.try(Unit, restart_server(program, arg, fd))
        _ : Nat <- Profile.mark(tick,"restart")
        IO.print("STARTED " ++ Text.choose(String, String.is_empty(arg), "native build", "Bun"))

def Next() -> Type:
  File & Maybe<&2, Watch>

def reject(running: Bool, file: File, previous: Watch) -> IO(Next):
  match running:
    case True{}:
      do IO<Next>:
        return (file, Some{previous})
    case False{}: IO.die(Next, 1, "Bwf dev could not start")

def activate(stable: Bool, file: File, project: Project, +current: Stamps, previous: Watch) -> IO(Next):
  match stable:
    case False{}: do IO<Next>: return (file, Some{previous})
    case True{}:
      do IO<Next>:
        start(project)
        return (file, Some{Watch{Some{current}, current, False{}, True{}}})

def migrated(reply: File & String, +project: Project, +current: Stamps, previous: Watch, running: Bool) -> IO(Next):
  match reply:
    case (file, "ok"):
      do IO<Next>:
        now : Stamps <- read(project)
        activate(equal(Some{current},now),file,project,current,previous)
    case (file, SNil{}):
      do IO<Next>:
        return (file, None{})
    case (file, _): reject(running, file, previous)

def migration(needed: Bool, file: File, enabled: Bool) -> IO(File & String):
  match needed:
    case True{}: phase(enabled, file, "MIGRATE", "prepare_dev_database")
    case False{}:
      do IO<File & String>:
        return (file, "ok")

def publish(stable: Bool, file: File, +project: Project, +current: Stamps, +served: Stamps,
            +fresh: Bool, +running: Bool, changed_sql: Bool) -> IO(Next):
  match stable:
    case False{}:
      do IO<Next>:
        return (file, Some{Watch{None{}, served, fresh, running}})
    case True{}:
      do IO<Next>:
        response : File & String <- migration(changed_sql, file, benchmark(project))
        migrated(response, project, current, Watch{Some{current}, served, fresh, running}, running)

def compiled(reply: File & String, +project: Project, +current: Stamps, served: Stamps,
             fresh: Bool, +running: Bool, changed_sql: Bool) -> IO(Next):
  match reply:
    case (file, SNil{}):
      do IO<Next>:
        return (file, None{})
    case (file, "assets"):
      do IO<Next>:
        IO.print_err("Bwf assets: ready")
        return (file, Some{Watch{Some{current}, current, fresh, running}})
    case (file, "built"):
      do IO<Next>:
        now : Stamps <- read(project)
        publish(equal(Some{current}, now), file, project, current, served, fresh, running, changed_sql)
    case (file, _): reject(running, file, Watch{Some{current}, served, fresh, running})

def flag(value: Bool) -> String:
  Text.choose(String, value, "1", "0")

def build(reply: File & String, project: Project, fresh: Bool) -> IO(File & String):
  match reply:
    case (file, "ok"):
      Project{_, _, _, +arg, _, enabled} = project
      phase(enabled, file, "BUILD " ++ flag(fresh), Text.choose(String, String.is_empty(arg), "native_entry", "js_entry"))
    case _:
      do IO<File & String>:
        return reply

def changed_file(subsequent: Bool, project: Project, changes: List<&2, String>) -> IO(Unit):
  match subsequent project changes:
    case True{} Project{root, _, _, _, _, _} path <> _:
      IO.print_err("Bwf edit: " ++ String.drop(path, 1n+String.length(root)))
    case _ _ _: do IO<Unit>: return Unit{}

def step(unchanged: Bool, +project: Project, +state: Watch, +current: Stamps, file: File) -> IO(Next):
  match unchanged:
    case True{}:
      do IO<Next>:
        wait_for_edit()
        return (file, Some{state})
    case False{}:
      Watch{_, +served, +fresh, running} = state
      +changes = Snapshot.changes(served, current)
      +subsequent = Bool.not(List.is_empty(&2, Snapshot.Stamp, served))
      do IO<Next>:
        changed_file(subsequent,project,changes)
        assets : File & String <- phase(benchmark(project), file, "ASSETS " ++ flag(subsequent && stylesheet(project, changes)), "build_assets")
        response : File & String <- build(assets, project, fresh)
        compiled(response, project, current, served, fresh, running, subsequent && List.any(~&2, ~String, ~sql_file, changes))

def check(+status: U32, +project: Project, +state: Watch, file: File) -> IO(Next):
  match status:
    case 0:
      Watch{previous, _, _, _} = state
      do IO<Next>:
        +current : Stamps <- read(project)
        step(equal(previous, current), project, state, current, file)
    case 1:
      do IO<Next>:
        return (file, None{})
    case 4294967295:
      do IO<Next>:
        IO.print_err("Bwf dev: reconnecting to the local database")
        start(project)
        return (file, Some{state})
    case _: IO.die(Next, 1, "Development server exited with " ++ U32.show(U32.sub(status, 2)))

@unsafe
def watch(input: Next, +project: Project) -> IO(Unit):
  match input:
    case (file, None{}): File.close(file)
    case (file, Some{state}):
      do IO<Unit>:
        status : U32 <- monitor_server()
        next : Next <- check(status, project, state, file)
        watch(next, project)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> root <> entry <> mode <> program <> argument <> output <> Nil{}:
      do IO<Unit>:
        IO.try(Unit, reserve_listener())
        setting : String <- Host.environment("BWF_BENCH_PHASES", "")
        file : File <- IO.try(File, File.open("/dev/stdin", "r"))
        watch((file, Some{Watch{None{}, [], String.eq(mode, "fresh"), False{}}}),
          Project{root, entry, program, argument, Result.default(&2, &2, String, U32, Url.parse_u32(output), 2), String.eq(setting, "1")})
    case _: IO.die(Unit, 1, "Expected root, entry point, build mode, executable, server argument and output fd")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
