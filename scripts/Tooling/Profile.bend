import Base
import ./Clock.bend as Clock
import ./Host.bend as Host

# Nested phases are separate from DevBench's top-level BENCH records.
def enabled(active: Bool) -> IO(Nat):
  match active:
    case True{}: Clock.microseconds()
    case False{}: do IO<Nat>: return 0n

def start() -> IO(Nat):
  do IO<Nat>:
    setting : String <- Host.environment("BWF_BENCH_PHASES","")
    enabled(String.eq(setting,"1"))

def mark(started: Nat, label: String) -> IO(Nat):
  match started:
    case Zero{}: do IO<Nat>: return 0n
    case Succ{n}:
      do IO<Nat>:
        +now : Nat <- Clock.microseconds()
        IO.print_err("BWF-PHASE " ++ label ++ " " ++ Nat.show(Nat.sub(now,Succ{n})))
        return now
