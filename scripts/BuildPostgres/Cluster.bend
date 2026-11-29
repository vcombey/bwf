import Base

def private_directory() -> IO(Result<&1, &1, U32 & String, String>):
  import "./supervisor.c"

def release() -> IO(Unit):
  import "./supervisor.c"

def start_child(log: String, program: String, args: List<String>, initializing: Bool) -> IO(Result<&1, &1, U32 & String, Unit>):
  import "./supervisor.c"

def child_status() -> IO(Maybe<U32>):
  import "./supervisor.c"

def owner_gone(timeout: U32) -> IO(Bool):
  import "./supervisor.c"

def when(-A: Type, condition: Bool, yes: Unit -> IO(A), no: Unit -> IO(A)) -> IO(A):
  match condition:
    case True{}: yes(Unit{})
    case False{}: no(Unit{})

def stop() -> IO(Unit):
  do IO<Unit>:
    return Unit{}

@unsafe
def wait_for_owner() -> IO(Unit):
  do IO<Unit>:
    closed : Bool <- owner_gone(50)
    when(Unit, closed, _ => stop(), _ => wait_for_owner())

def until(-A: Type, +deadline: Nat, error: String, retry: Unit -> IO(A)) -> IO(A):
  do IO<A>:
    now : Nat <- IO.now()
    when(A, Nat.is_ge(now, deadline), _ => IO.die(A, 1, error), retry)

def init_status(status: Maybe<U32>, pending: Unit -> IO(Bool)) -> IO(Bool):
  match status:
    case Some{0}:
      do IO<Bool>:
        return True{}
    case Some{_}: IO.die(Bool, 1, "Could not initialize the build database")
    case None{}: pending(Unit{})

@unsafe
def wait_for_init(+deadline: Nat) -> IO(Bool):
  do IO<Bool>:
    closed : Bool <- owner_gone(50)
    when(Bool, closed, _ => do IO<Bool>: return False{}, _ =>
      do IO<Bool>:
        status : Maybe<U32> <- child_status()
        init_status(status, _ => until(Bool, deadline, "Timed out initializing the build database", _ => wait_for_init(deadline))))

def connected(result: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Bool:
  match result:
    case Done{(0, _)}: True{}
    case _: False{}

def announce(directory: String) -> IO(Unit):
  do IO<Unit>:
    IO.print(directory)
    wait_for_owner()

@unsafe
def wait_for_server(+binaries: String, +directory: String, +deadline: Nat) -> IO(Bool):
  do IO<Bool>:
    closed : Bool <- owner_gone(50)
    when(Bool, closed, _ => do IO<Bool>: return False{}, _ =>
      do IO<Bool>:
        status : Maybe<U32> <- child_status()
        when(Bool, Maybe.is_some(&1, U32, status), _ => IO.die(Bool, 1, "Could not start the build database"), _ =>
          do IO<Bool>:
            ready : Result<&1, &1, U32 & String, U32 & (String & String)> <-
              Process.run(binaries ++ "/pg_isready", ["-q", "-h", directory, "-p", "55492", "-d", "postgres", "-t", "1"], "", 4096, 1500)
            when(Bool, connected(ready), _ => do IO<Bool>: return True{},
              _ => until(Bool, deadline, "Could not start the build database",
                         _ => wait_for_server(binaries, directory, deadline)))))

def start_postgres(+binaries: String, +directory: String) -> IO(Bool):
  do IO<Bool>:
    closed : Bool <- owner_gone(0)
    when(Bool, closed, _ => do IO<Bool>: return False{}, _ =>
      do IO<Bool>:
        _ : Unit <- IO.try(Unit, start_child(directory ++ "/postgres.log", binaries ++ "/postgres",
          ["-D", directory ++ "/postgres", "-k", directory, "-p", "55492", "-h", ""], False{}))
        started : Nat <- IO.now()
        wait_for_server(binaries, directory, Nat.add(started, 30000n)))

def supervise(+binaries: String, +directory: String) -> IO(Bool):
  do IO<Bool>:
    _ : Unit <- IO.try(Unit, start_child(directory ++ "/postgres.log", binaries ++ "/initdb",
      ["-D", directory ++ "/postgres", "--no-locale", "--encoding=UTF8", "--auth-local=trust", "--auth-host=reject"], True{}))
    start : Nat <- IO.now()
    initialized : Bool <- wait_for_init(Nat.add(start, 60000n))
    when(Bool, initialized, _ => start_postgres(binaries, directory), _ => do IO<Bool>: return False{})
