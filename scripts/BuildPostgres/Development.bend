import Base
import ../Tooling/Host.bend as Host
import ../../libs/http/Text.bend as Text

def shell_escape(value: String) -> String:
  match value:
    case SNil{}: ""
    case SCon{'\'', rest}: "'\\''" ++ shell_escape(rest)
    case SCon{c, rest}: SCon{c, shell_escape(rest)}

def shell_argument(value: String) -> String:
  "'" ++ shell_escape(value) ++ "'"

def run_postgres(program: String, args: List<String>, +quiet: Bool) -> IO(Unit):
  do IO<Unit>:
    +output : String <- Host.run(program, args)
    Text.choose(IO(Unit), quiet || String.is_empty(output),
      do IO<Unit>: return Unit{}, IO.print_err(String.trim(output)))

def initialize(ready: Bool, binaries: String, data: String, quiet: Bool) -> IO(Unit):
  match ready:
    case True{}:
      do IO<Unit>:
        return Unit{}
    case False{}: run_postgres(binaries ++ "/initdb",
      ["-D", data, "--no-locale", "--encoding=UTF8", "--auth-local=trust", "--auth-host=reject"], quiet)

def start_status(result: U32 & (String & String), controller: String, +data: String,
                 socket: String, port: String, quiet: Bool) -> IO(Unit):
  match result:
    case (0, _):
      do IO<Unit>:
        return Unit{}
    case (3, _):
      options = "-k " ++ shell_argument(socket) ++ " -p " ++ shell_argument(port) ++ " -h ''"
      run_postgres(controller,
        ["-D", data, "-l", Host.parent(data) ++ "/postgres.log", "-o", options, "-w", "start"], quiet)
    case _:
      do IO<Unit>:
        _ : String <- Host.process_result(result)
        return Unit{}

def start(+binaries: String, +data: String, +socket: String, +port: String, +quiet: Bool) -> IO(Unit):
  +controller = binaries ++ "/pg_ctl"
  do IO<Unit>:
    Host.command("mkdir", ["-p", "-m", "700", "--", socket])
    initialized : Bool <- Host.is_file(data ++ "/PG_VERSION")
    initialize(initialized, binaries, data, quiet)
    status : U32 & (String & String) <- IO.try(U32 & (String & String),
      Process.run(controller, ["-D", data, "status"], "", 4096, 10000))
    start_status(status, controller, data, socket, port, quiet)
    IO.print("postgresql:///postgres?host=" ++ Text.encode(socket) ++ "&port=" ++ port ++ "&connect_timeout=3")
