import Base
import ./Bench.bend as Bench
import ./Fixture.bend as F
import ./Observe.bend as O
import ../Probe.bend as Probe
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Hash.bend as Hash
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Source is Data:
  Source{file: String, text: String, marker: String, path: String}

def changed(+s: O.Server, +original: Source, replacement: String, +expect: String) -> IO(Nat):
  Source{file, text, marker, path} = original
  do IO<Nat>:
    start : Nat <- IO.now()
    F.edit(file, text, marker, replacement)
    O.wait_page(s, path, expect, start, 1800000n)

def revisions(cases: List<&2, String>, +s: O.Server, +file: Source, +controller: Bool, before: String, +binary: String, times: List<&2, Nat>) -> IO(String):
  match cases:
    case Nil{}:
      +sorted = List.sort(~Nat, ~Nat.is_le, times)
      a = Maybe.default(&2, Nat, List.get(&2, Nat, sorted, 1n), 0n)
      b = Maybe.default(&2, Nat, List.get(&2, Nat, sorted, 2n), 0n)
      do IO<String>:
        IO.print("Median save to verified " ++ Text.choose(String, controller, "controller response", "HTML") ++ ": " ++ Nat.show(Nat.div(Nat.add(a,b),2n)) ++ " ms")
        return before
    case +value <> rest:
      do IO<String>:
        +elapsed : Nat <- changed(s, file, Text.choose(String, controller, "Health200{" ++ Json.quote(value) ++ "}", value), value)
        +hash : String <- Hash.file(binary)
        Probe.expect(Bool.not(String.eq(hash, before)), "Edited source served without a new binary")
        IO.print(value ++ ": " ++ Nat.show(elapsed) ++ " ms")
        revisions(rest, s, file, controller, hash, binary, elapsed <> times)

def edits(+s: O.Server, +file: Source, cases: List<&2, String>, +controller: Bool, before: String, times: List<&2, Nat>) -> IO(String):
  O.Server{_, _, _, +binary} = s
  revisions(cases, s, file, controller, before, binary, times)

def login() -> String:
  "<h1>Sign in</h1>"

def health() -> String:
  "Health200{\"ok\"}"

def log_offset(log: String) -> IO(Nat):
  do IO<Nat>:
    text : String <- Host.read(log)
    return String.length(text)

def verify_page(+base: String, +path: String, expected: String) -> IO(Unit):
  do IO<Unit>:
    value : Maybe<&2, String> <- O.fetch(base, path)
    Probe.expect(O.page(value, path, expected), "Expected the previous page at " ++ path)

def repair(+s: O.Server, view: Source, +before: String, ctrl: Bool) -> IO(Unit):
  O.Server{+base, +log, _, +binary} = s
  Source{+path, +source, _, _} = view
  do IO<Unit>:
    report : String <- Host.read(log)
    checks : Nat <- O.checker(String.lines(report), 0n)
    Probe.expect(Nat.is_le(Text.choose(Nat, ctrl, 9n, 5n), checks), "Missing typecheck records")
    offset : Nat <- log_offset(log)
    start : Nat <- IO.now()
    Host.write(path, source ++ "\ndef invalid_view() -> U32:\n  \"oops\"\n")
    O.diagnostic(s, offset, "invalid_view", start)
    kept : String <- Hash.file(binary)
    Probe.expect(String.eq(before, kept), "Failed check replaced the running build")
    verify_page(base, "/login", login())
    _ : Nat <- changed(s, Source{path, source, login(), "/login"}, "<h1>View repaired</h1>", "<h1>View repaired</h1>")
    fixed : String <- Hash.file(binary)
    Probe.expect(Bool.not(String.eq(before, fixed)), "Repaired view was not compiled")
    IO.print("PASS invalid view rejected, previous HTTP page preserved, repaired view served")

def schema(+s: O.Server, +app: String, action: Source) -> IO(Unit):
  O.Server{base, +log, _, _} = s
  Source{action_file, action_text, _, _} = action
  +journal = app ++ "/Application/Journal.bend"
  do IO<Unit>:
    offset : Nat <- log_offset(log)
    query : String <- Host.read(journal)
    start : Nat <- IO.now()
    F.edit(journal, query, "''::text AS body", "a.reload_body AS body")
    O.diagnostic(s, offset, "reload_body", start)
    verify_page(base, "/healthz", "ok")
    F.edit(action_file, action_text, health(), "Health200{\"schema ready\"}")
    save : Nat <- IO.now()
    Host.write(app ++ "/Application/Migrations/004_reload_column.sql", "ALTER TABLE articles ADD COLUMN reload_body text NOT NULL DEFAULT '';")
    _ : Nat <- O.wait_page(s, "/healthz", "schema ready", save, 90000n)
    O.applied(log, "004_reload_column.sql")
    IO.print("PASS SQL edit rejected against old schema and served after migration")

def contract(result: Maybe<&2, String>) -> IO(Unit):
  match result:
    case Some{body}:
      do IO<Unit>:
        doc : Json.Json <- Probe.parse(Json.parse(body))
        Probe.expect(Doc.exists(Doc.get(Doc.get(doc, "paths"), "/login")), "OpenAPI document lacks /login")
    case None{}: IO.die(Unit, 1, "Could not read OpenAPI document")

def verify(+tmp: String, +server: O.Server, +ctrl: Bool, cache: Bool, start: Nat) -> IO(Unit):
  O.Server{base, log, _, +binary} = server
  +app = tmp ++ "/examples/canonical"
  +view_file = app ++ "/Web/View/Account.bsx"
  +health_file = app ++ "/Web/Controller/Health/Check.bend"
  do IO<Unit>:
    first : Nat <- O.wait_page(server, "/login", login(), start, 1800000n)
    IO.print("Cold dev to first HTTP 200: " ++ Nat.show(first) ++ " ms")
    text : String <- Host.read(view_file)
    +view : Source = Source{view_file, text, login(), "/login"}
    original : String <- Hash.file(binary)
    +compiled : String <- edits(server, view, ["<h1>Sign in to Journal</h1>", "<h2 class=\"italic\">Journal &amp; café</h2>",
      "<h1>&lt;Entrer&gt;</h1>", login()], False{}, original, [])
    spec : Maybe<&2, String> <- O.fetch(base, "/docs/openapi.json")
    contract(spec)
    action_text : String <- Host.read(health_file)
    +action : Source = Source{health_file, action_text, health(), "/healthz"}
    hash : String <- Lex.select(IO(String), ctrl, _ => edits(server, action, ["edited A", "edited B", "edited C", "ok"], True{}, compiled, []),
      _ => IO.pure(String, compiled))
    Lex.select(IO(Unit), cache, _ => repair(server, view, hash, ctrl), _ => IO.pure(Unit, Unit{}))
    O.applied(log, "001_initial.sql")
    Lex.select(IO(Unit), ctrl, _ => schema(server, app, action), _ => IO.pure(Unit, Unit{}))

def probe(+tmp: String, pid: String, options: F.Options) -> IO(Unit):
  F.Options{target, ctrl, _, cache} = options
  binary = tmp ++ "/build/dev-app" ++ Text.choose(String, String.eq(target, "js"), ".js", "")
  do IO<Unit>:
    port : String <- Host.read(tmp ++ "/port")
    stamp : String <- Host.read(tmp ++ "/started")
    start : Nat = Maybe.default(&2, Nat, Nat.read(String.trim(stamp)), 0n)
    verify(tmp, O.Server{"http://127.0.0.1:" ++ port, tmp ++ "/dev.log", pid, binary}, ctrl, cache, start)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "bench-config" <> tmp <> flags:
      do IO<Unit>:
        config : Bench.Options <- Bench.flags(flags, "both", 12n, "")
        Bench.config(tmp, config)
    case _ <> "bench-prepare" <> root <> +tmp <> target <> Nil{}:
      do IO<Unit>:
        F.setup(root, tmp, F.Options{target, False{}, False{}, True{}})
        Bench.seed(tmp)
    case _ <> "bench-probe" <> +tmp <> pid <> target <> flags:
      do IO<Unit>:
        config : Bench.Options <- Bench.flags(flags, "both", 12n, "")
        port : String <- Host.read(tmp ++ "/port")
        Bench.run(O.Server{"http://127.0.0.1:" ++ port, tmp ++ "/dev.log", pid, ""}, tmp, target, config)
    case _ <> "prepare" <> root <> tmp <> flags:
      do IO<Unit>:
        options : F.Options <- F.flags(flags, "js", False{}, False{}, True{})
        F.setup(root, tmp, options)
    case _ <> "probe" <> tmp <> pid <> flags:
      do IO<Unit>:
        options : F.Options <- F.flags(flags, "js", False{}, False{}, True{})
        probe(tmp, pid, options)
    case _: IO.die(Unit, 1, "Expected prepare or probe")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
