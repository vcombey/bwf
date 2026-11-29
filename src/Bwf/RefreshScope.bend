import Base

def tracking(operation: U32) -> IO(String):
  import "./effs/tracking.c"
  import "./effs/tracking.js"

# Wait briefly for the first LISTEN. On timeout, attachment forces a catch-up.
def ready(retries: Nat, state: String) -> IO(String):
  match retries state:
    case 1n+remaining "wait":
      do IO<String>:
        IO.sleep(5)
        next : String <- tracking(0)
        ready(remaining, next)
    case _ "wait": IO.pure(String, "*")
    case _ changes: IO.pure(String, changes)

def begin() -> IO(String):
  do IO<String>:
    first : String <- tracking(0)
    ready(20n, first)

def finish() -> IO(String):
  tracking(1)

def subscription_id() -> IO(String):
  tracking(2)
