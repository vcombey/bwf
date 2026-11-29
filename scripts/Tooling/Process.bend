import Base

# Command output and signals stay connected to the caller's terminal.
def invoke(args: List<String>, replace: Bool) -> IO(Result<&1, &1, U32 & String, U32>):
  import "./process.c"

def open_channel(args: List<String>) -> IO(Result<&1, &1, U32 & String, U32 & (File & File)>):
  import "./process.c"

def wait_child(pid: U32) -> IO(Result<&1, &1, U32 & String, U32>):
  import "./process.c"

def completed(code: U32) -> IO(Unit):
  match code:
    case 0:
      do IO<Unit>:
        return Unit{}
    case _: IO.exit(code)

def run(args: List<String>) -> IO(Unit):
  do IO<Unit>:
    code : U32 <- IO.try(U32, invoke(args, False{}))
    completed(code)

def exec(args: List<String>) -> IO(Unit):
  do IO<Unit>:
    code : U32 <- IO.try(U32, invoke(args, True{}))
    completed(code)
