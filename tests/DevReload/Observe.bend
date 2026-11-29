import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Server is Data:
  Server{base: String, log: String, pid: String, binary: String}

def body(result: U32 & (String & String)) -> Maybe<&2, String>:
  match result:
    case (0, (+text, _)): Lex.select(Maybe<&2, String>, String.ends_with(text, "\n200"),
      _ => Some{String.take(text, Nat.sub(String.length(text), 4n))}, _ => None{})
    case _: None{}

def fetch(base: String, path: String) -> IO(Maybe<&2, String>):
  do IO<Maybe<&2, String>>:
    out : U32 & (String & String) <- Probe.command("curl", ["-s", "--max-time", "2", "-w", "\n%{http_code}", base ++ path], "")
    return body(out)

def page(value: Maybe<&2, String>, +path: String, +expected: String) -> Bool:
  match value:
    case Some{+text}: Lex.select(Bool, String.eq(path, "/healthz"), _ => String.eq(text, expected), _ =>
      String.contains(text, expected) && (Bool.not(String.eq(path, "/login")) || String.contains(text, "name=\"_csrf\"")))
    case None{}: False{}

def alive(result: U32 & (String & String)) -> Bool:
  match result:
    case (0, _): True{}
    case _: False{}

def pending(+server: Server, +start: Nat, limit: Nat, reason: String) -> IO(Unit):
  Server{_, +log, pid, _} = server
  do IO<Unit>:
    now : Nat <- IO.now()
    status : U32 & (String & String) <- Probe.command("kill", ["-0", pid], "")
    Lex.select(IO(Unit), alive(status) && Nat.is_lt(Nat.sub(now, start), limit), _ => IO.sleep(10), _ =>
      do IO<Unit>:
        +output : String <- Host.read(log)
        IO.die(Unit, 1, reason ++ "\n" ++ String.drop(output, Nat.sub(String.length(output), 4000n))))

@unsafe
def wait_page(+server: Server, +path: String, +expected: String, +start: Nat, +limit: Nat) -> IO(Nat):
  Server{base, _, _, _} = server
  do IO<Nat>:
    value : Maybe<&2, String> <- fetch(base, path)
    Lex.select(IO(Nat), page(value, path, expected), _ =>
      do IO<Nat>:
        now : Nat <- IO.now()
        return Nat.sub(now, start), _ =>
      do IO<Nat>:
        pending(server, start, limit, "Missing HTTP response at " ++ path)
        wait_page(server, path, expected, start, limit))

@unsafe
def diagnostic(+server: Server, +offset: Nat, +needle: String, +start: Nat) -> IO(Unit):
  Server{_, log, _, _} = server
  do IO<Unit>:
    output : String <- Host.read(log)
    +suffix : String = String.drop(output, offset)
    Lex.select(IO(Unit), String.contains(suffix, needle) && String.contains(suffix, "Bwf dev:"), _ => do IO<Unit>: return Unit{}, _ =>
      do IO<Unit>:
        pending(server, start, 45000n, "Missing diagnostic for " ++ needle)
        diagnostic(server, offset, needle, start))

def occurrences(lines: List<&2, String>, +wanted: String) -> Nat:
  match lines:
    case Nil{}: 0n
    case text <> rest: Nat.add(Text.choose(Nat, String.eq(text, wanted), 1n, 0n), occurrences(rest, wanted))

def applied(log: String, +file: String) -> IO(Unit):
  do IO<Unit>:
    value : String <- Host.read(log)
    Probe.expect(Nat.is_eq(occurrences(String.lines(value), "Applied " ++ file), 2n), "Expected both databases to apply " ++ file)

def checker(lines: List<&2, String>, +count: Nat) -> IO(Nat):
  match lines:
    case Nil{}:
      do IO<Nat>:
        return count
    case +text <> +rest:
      Lex.select(IO(Nat), String.starts_with(text, "Bwf typecheck:"), _ =>
        do IO<Nat>:
          IO.print(text)
          Probe.expect(String.contains(text, Text.choose(String, Nat.is_eq(count, 0n), "primed", "reused")), "Unexpected checker state")
          checker(rest, Nat.add(count, 1n)), _ => checker(rest, count))
