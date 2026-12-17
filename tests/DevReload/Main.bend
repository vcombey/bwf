import Base
import ./Bench.bend as Bench
import ./Fixture.bend as F
import ./Observe.bend as O
import ../Probe.bend as Probe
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

def stylesheet(binary: String, value: String) -> IO(Unit):
  do IO<Unit>:
    css : String <- Host.read(Host.parent(Host.parent(binary)) ++ "/static/app.css")
    +found : Bool = String.contains(css,"min-height:173px")
    Probe.expect(Text.choose(Bool,String.contains(value,"min-h-[173px]"),found,Bool.not(found)),
      "Tailwind did not reflect adding or removing the class")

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
        Lex.select(IO(Unit),controller,_ => do IO<Unit>: return Unit{},_ => stylesheet(binary,value))
        IO.print(value ++ ": " ++ Nat.show(elapsed) ++ " ms")
        revisions(rest, s, file, controller, hash, binary, elapsed <> times)

def edits(+s: O.Server, +file: Source, cases: List<&2, String>, +controller: Bool, before: String, times: List<&2, Nat>) -> IO(String):
  O.Server{_, _, _, +binary} = s
  revisions(cases, s, file, controller, before, binary, times)

def login() -> String:
  "<h1 class=\"text-3xl font-semibold\">Sign in</h1>"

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

def dependencies(+s: O.Server, +app: String) -> IO(Unit):
  O.Server{+base, +log, _, _} = s
  +shared = app ++ "/components/Feed.bend"
  +contract = app ++ "/openapi.yaml"
  +feed = app ++ "/routes/get.bend"
  do IO<Unit>:
    component : String <- Host.read(shared)
    _ : Nat <- changed(s,Source{shared,component,"id=\"article-feed\"","/"},"id=\"article-feed\" data-changed=\"yes\"","data-changed")
    +doc : String <- Host.read(contract)
    offset : Nat <- log_offset(log)
    start : Nat <- IO.now()
    F.edit(contract,doc,"title: Bwf Journal","title: 42")
    O.diagnostic(s,offset,"info.title",start)
    verify_page(base,"/","data-changed")
    # A changed projected record must invalidate the SQL even when no
    # query text changed. The previous valid page remains available.
    before : Nat <- log_offset(log)
    saved : Nat <- IO.now()
    Host.write(contract,Probe.replace(Probe.replace(doc,"published: {type: string, description: Formatted publication date used in the view.","printedAt: {type: string, description: Formatted publication date used in the view."),
      "[article, published, owner]","[article, printedAt, owner]"))
    O.diagnostic(s,before,"missing columns: printedAt",saved)
    verify_page(base,"/","data-changed")
    _ : Nat <- changed(s,Source{contract,doc,"title: Bwf Journal","/docs"},"title: Journal updated","Journal updated")
    query : String <- Host.read(feed)
    _ : Nat <- changed(s,Source{feed,query,"FROM articles\n          CROSS JOIN LATERAL unnest(tags) AS tag","/"},
      "FROM (VALUES ('newtag'::text), ('other'::text)) AS tags(tag)","newtag")
    IO.print("PASS shared component, invalid contract, projection invalidation, updated document and changed SQL served")

def schema(+s: O.Server, +app: String, action: Source) -> IO(Unit):
  O.Server{base, +log, _, _} = s
  Source{action_file, action_text, _, _} = action
  +feed = app ++ "/routes/get.bend"
  do IO<Unit>:
    offset : Nat <- log_offset(log)
    query : String <- Host.read(feed)
    start : Nat <- IO.now()
    F.edit(feed, query, "a.description,", "a.reload_body AS description,")
    O.diagnostic(s, offset, "reload_body", start)
    verify_page(base, "/healthz", "ok")
    F.edit(action_file, action_text, health(), "Health200{\"schema ready\"}")
    Host.command("mkdir", [app ++ "/Application"])
    Host.command("mv", [app ++ "/Migrations", app ++ "/Application/Migrations"])
    save : Nat <- IO.now()
    Host.write(app ++ "/Application/Migrations/001_reload_column.sql", "ALTER TABLE articles ADD COLUMN reload_body text NOT NULL DEFAULT '';")
    _ : Nat <- O.wait_page(s, "/healthz", "schema ready", save, 90000n)
    O.applied(log, "001_reload_column.sql")
    IO.print("PASS SQL edit rejected against old schema and served after moving and updating migrations")

def verify(+tmp: String, +server: O.Server, +ctrl: Bool, +cache: Bool, start: Nat) -> IO(Unit):
  O.Server{_, log, _, +binary} = server
  +app = tmp ++ "/examples/canonical"
  +view_file = app ++ "/routes/login/get.bend"
  +health_file = app ++ "/routes/healthz/get.bend"
  do IO<Unit>:
    first : Nat <- O.wait_page(server, "/login", login(), start, 1800000n)
    IO.print("Cold dev to first HTTP 200: " ++ Nat.show(first) ++ " ms")
    text : String <- Host.read(view_file)
    +view : Source = Source{view_file, text, login(), "/login"}
    original : String <- Hash.file(binary)
    +compiled : String <- edits(server, view, ["<h1>Sign in to Journal</h1>", "<h2 class=\"min-h-[173px]\">Journal &amp; café</h2>",
      "<h1>&lt;Entrer&gt;</h1>", login()], False{}, original, [])
    action_text : String <- Host.read(health_file)
    +action : Source = Source{health_file, action_text, health(), "/healthz"}
    hash : String <- Lex.select(IO(String), ctrl, _ => edits(server, action, ["edited A", "edited B", "edited C", "ok"], True{}, compiled, []),
      _ => do IO<String>: return compiled)
    Lex.select(IO(Unit), cache, _ => repair(server, view, hash, ctrl), _ => do IO<Unit>: return Unit{})
    O.applied(log, "000_journal_schema.sql")
    Lex.select(IO(Unit), ctrl && cache, _ => dependencies(server, app), _ => do IO<Unit>: return Unit{})
    Lex.select(IO(Unit), ctrl, _ => schema(server, app, action), _ => do IO<Unit>: return Unit{})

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
