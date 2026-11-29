import Base
import ./Fixture.bend as F
import ./Observe.bend as O
import ../Probe.bend as Probe
import ../../scripts/Tooling/Clock.bend as Clock
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Options is Data:
  Options{target: String, samples: Nat, csv: String}

def flags(args: List<String>, target: String, samples: Nat, csv: String) -> IO(Options):
  match args:
    case Nil{}: IO.pure(Options, Options{target, samples, csv})
    case "--target" <> +value <> rest:
      do IO<Options>:
        Probe.expect(List.contains(~String, ~String.eq, ["js","native","both"], value), "Expected --target js, native or both")
        flags(rest, value, samples, csv)
    case "--csv" <> path <> rest: flags(rest, target, samples, path)
    case "--samples" <> arg <> rest:
      +n = Maybe.default(&2, Nat, Nat.read(arg), 0n)
      do IO<Options>:
        Probe.expect(Nat.is_lt(0n, n), "--samples must be positive")
        flags(rest, target, n, csv)
    case _: IO.die(Options, 1, "Expected --target, --samples or --csv")

def config(tmp: String, options: Options) -> IO(Unit):
  Options{+target, _, +csv} = options
  do IO<Unit>:
    Host.write(tmp ++ "/targets", Text.choose(String, String.eq(target, "both"), "js\nnative", target) ++ "\n")
    Lex.select(IO(Unit), String.is_empty(csv), _ => IO.pure(Unit, Unit{}), _ =>
      Host.write(csv, "target,round,change,assets_ms,compile_ms,runtime_migration_ms,save_to_http_ms\n"))

def seed(+tmp: String) -> IO(Unit):
  +app = tmp ++ "/examples/canonical/Application"
  +api = app ++ "/Articles.bend"
  do IO<Unit>:
    sql : String <- Host.read(api)
    F.edit(api, sql, "SELECT id, title, body, author_id\n      FROM articles",
      "SELECT a.id, a.title, COALESCE(row_to_json(a)::text, '') AS body, a.author_id\n      FROM (SELECT * FROM articles) AS a")
    Host.write(app ++ "/Migrations/004_benchmark.sql", "INSERT INTO users (id,email,password_hash) VALUES ('bench','bench@example.test','unused');\nINSERT INTO articles (id,title,body,author_id) VALUES ('probe','Benchmark','Initial body','bench');\n")

def payload(raw: Json.Json) -> Json.Json:
  match raw:
    case Json.Str{text}: Result.default(&2, &2, String, Json.Json, Json.parse(text), Json.Null{})
    case _: Json.Null{}

def article(xs: List<&2, Json.Json>) -> Json.Json:
  match xs:
    case Nil{}: Json.Null{}
    case +row <> rest:
      Lex.select(Json.Json, String.eq(Doc.text(Doc.get(row, "id")), "probe"), _ => payload(Doc.get(row, "body")), _ => article(rest))

def field(response: Maybe<&2, String>, name: String) -> Json.Json:
  match response:
    case Some{body}: Doc.get(article(Doc.items(Result.default(&2, &2, String, Json.Json, Json.parse(body), Json.Null{}))), name)
    case None{}: Json.Null{}

type Expect is Data:
  Page{text: String}
  Column{name: String, value: String}

def matches(expect: Expect, response: Maybe<&2, String>, path: String) -> Bool:
  match expect:
    case Page{text}: O.page(response, path, text)
    case Column{name, value}: String.eq(Doc.text(field(response, name)), value)

def failure(lines: List<&2, String>) -> Bool:
  match lines:
    case Nil{}: False{}
    case +line <> rest: (String.starts_with(line, "Bwf dev:") && Bool.not(String.starts_with(line, "Bwf dev: started "))) || failure(rest)

type Observation is Data:
  Observed{at: Nat, log: String}

@unsafe
def await_response(+s: O.Server, +offset: Nat, +path: String, +expect: Expect, +start: Nat, +limit: Nat) -> IO(Observation):
  O.Server{base, log, _, _} = s
  do IO<Observation>:
    text : String <- Host.read(log)
    +recent : String = String.drop(text, offset)
    Probe.expect(Bool.not(failure(String.lines(recent))), recent)
    ok : Bool <- Lex.select(IO(Bool), String.contains(recent, "Bwf dev: started "), _ =>
      do IO<Bool>:
        value : Maybe<&2, String> <- O.fetch(base, path)
        return matches(expect, value, path), _ => IO.pure(Bool, False{}))
    Lex.select(IO(Observation), ok, _ =>
      do IO<Observation>:
        at : Nat <- Clock.microseconds()
        return Observed{at, recent}, _ =>
      do IO<Observation>:
        O.pending(s, start, limit, "New response missing on " ++ path)
        await_response(s, offset, path, expect, start, limit))

def pad(n: Nat, width: Nat) -> String:
  +digits = Nat.show(n)
  String.repeat("0", Nat.sub(width, String.length(digits))) ++ digits

type Files is Data:
  Files{root: String, controller: String, view: String}

type Edit is Data:
  Edit{file: String, source: String, path: String, expected: Expect, migration: String}

def change(+case_name: String, files: Files, +n: Nat) -> Edit:
  Files{+root, controller, view} = files
  +tag = "bench_" ++ pad(n, 2n)
  +app = root ++ "/examples/canonical"
  +i = Nat.show(n)
  Lex.select(Edit, String.eq(case_name, "controller"), _ =>
    Edit{app ++ "/Web/Controller/Health/Check.bend", Probe.replace(controller, "Health200{\"ok\"}", "Health200{\"revision-\" ++ U32.show(U32.add(" ++ i ++ ", 100))}"),
      "/healthz", Page{"revision-" ++ Nat.show(Nat.add(n,100n))}, ""}, _ =>
    Lex.select(Edit, String.eq(case_name, "view"), _ =>
      +heading = "<h1 class=\"italic\">Sign in " ++ tag ++ "</h1>"
      Edit{app ++ "/Web/View/Account.bsx", Probe.replace(view, "<h1>Sign in</h1>", heading), "/login", Page{heading}, ""}, _ =>
      +name = pad(Nat.add(n,4n),3n) ++ "_" ++ tag ++ ".sql"
      Edit{app ++ "/Application/Migrations/" ++ name, "ALTER TABLE articles ADD COLUMN " ++ tag ++ " text NOT NULL DEFAULT 'value_" ++ i ++ "';\n",
        "/api/articles", Column{tag, "value_" ++ i}, name}))

def precondition(expect: Expect, file: String, base: String) -> IO(Unit):
  match expect:
    case Page{_}: IO.pure(Unit, Unit{})
    case Column{tag, _}:
      do IO<Unit>:
        exists : Bool <- Host.is_file(file)
        +value : Maybe<&2, String> <- O.fetch(base, "/api/articles")
        Probe.expect(Bool.not(exists) && String.eq(Doc.text(field(value,"id")), "probe") && Bool.not(Doc.exists(field(value,tag))), "Migration fixture already present or probe missing")

def elapsed(observation: Observation, start: Nat) -> IO(Observation):
  Observed{end, log} = observation
  IO.pure(Observation, Observed{Nat.sub(end, start), log})

def measure(+s: O.Server, edit: Edit, +tmp: String) -> IO(Observation):
  O.Server{base, log, _, _} = s
  Edit{+file, source, path, +expect, _} = edit
  +pending = tmp ++ "/editor-save.tmp"
  do IO<Observation>:
    precondition(expect, file, base)
    Host.write(pending, source)
    contents : String <- Host.read(log)
    offset : Nat = String.length(contents)
    timeout_start : Nat <- IO.now()
    start : Nat <- Clock.microseconds()
    Host.command("mv", ["-f", pending, file])
    observed : Observation <- await_response(s, offset, path, expect, timeout_start, 120000n)
    elapsed(observed, start)

type Phase is Data:
  Phase{name: String, us: Nat}

def phase(parts: List<&2, String>, tail: List<&2, Phase>) -> List<&2, Phase>:
  match parts:
    case _ <> name <> value <> Nil{}: Phase{name, Maybe.default(&2, Nat, Nat.read(value), 0n)} <> tail
    case _: Phase{"invalid",0n} <> tail

def phases(lines: List<&2, String>) -> List<&2, Phase>:
  match lines:
    case Nil{}: []
    case +line <> rest:
      +tail = phases(rest)
      Lex.select(List<&2, Phase>, String.starts_with(line, "BENCH "), _ => phase(String.split(line, ' '), tail), _ => tail)

type Row is Data:
  Row{change: String, compile: Nat, http: Nat}

def ms(+us: Nat) -> String:
  Nat.show(Nat.div(us, 1000n)) ++ "." ++ pad(Nat.mod(us,1000n), 3n)

def append(path: String, row: String) -> IO(Unit):
  do IO<Unit>:
    f : File <- IO.try(File, File.open(path, "a"))
    done : File & Result<&1, &1, U32 & String, Unit> <- File.write(f, row ++ "\n")
    Host.write_contents(done)

def migration(xs: List<&2, Phase>, +name: String, +log: String) -> IO(Nat):
  match xs:
    case Nil{}:
      do IO<Nat>:
        Probe.expect(String.is_empty(name), "Missing runtime migration timing")
        return 0n
    case Phase{"prepare_dev_database", n} <> Nil{}:
      do IO<Nat>:
        Probe.expect(Bool.not(String.is_empty(name)) && Nat.is_eq(O.occurrences(String.lines(log), "Applied " ++ name), 2n), "Expected both databases to apply " ++ name)
        return n
    case _: IO.die(Nat, 1, "Unexpected benchmark phases: " ++ log)

def record(xs: List<&2, Phase>, +log: String, +target: String, +round: Nat, +label: String, name: String, +http: Nat, +csv: String) -> IO(Row):
  match xs:
    case Phase{"build_assets", assets} <> Phase{phase_name, +compiled} <> rest:
      do IO<Row>:
        Probe.expect(String.eq(phase_name, target ++ "_entry") && String.contains(log, "Bwf typecheck: reused"), log)
        migrated : Nat <- migration(rest, name, log)
        Lex.select(IO(Unit), String.is_empty(csv), _ => IO.pure(Unit, Unit{}), _ =>
          append(csv, String.join([target, Nat.show(round), label, ms(assets), ms(compiled), ms(migrated), ms(http)], ",")))
        IO.print(target ++ " " ++ pad(round,2n) ++ " " ++ label ++ " compile " ++ ms(compiled) ++ " ms, save-to-HTTP " ++ ms(http) ++ " ms")
        return Row{label, compiled, http}
    case _: IO.die(Row, 1, "Missing benchmark phases: " ++ log)

def received(observed: Observation, edit: Edit, target: String, round: Nat, label: String, csv: String) -> IO(Row):
  Observed{http, +log} = observed
  Edit{_, _, _, _, name} = edit
  record(phases(String.lines(log)), log, target, round, label, name, http, csv)

def cases(xs: List<&2, String>, +s: O.Server, +files: Files, +target: String, +round: Nat, +csv: String, rows: List<&2, Row>) -> IO(List<&2, Row>):
  match xs:
    case Nil{}: IO.pure(List<&2, Row>, rows)
    case +label <> rest:
      Files{tmp, _, _} = files
      +edit = change(label, files, round)
      do IO<List<&2, Row>>:
        result : Observation <- measure(s, edit, tmp)
        row : Row <- received(result, edit, target, round, label, csv)
        cases(rest, s, files, target, round, csv, row <> rows)

def order(i: Nat) -> List<&2, String>:
  match i:
    case 0n: ["controller", "view", "schema"]
    case 1n: ["controller", "schema", "view"]
    case 2n: ["view", "controller", "schema"]
    case 3n: ["view", "schema", "controller"]
    case 4n: ["schema", "controller", "view"]
    case _: ["schema", "view", "controller"]

def rounds(left: Nat, +i: Nat, +s: O.Server, +files: Files, +target: String, +csv: String, rows: List<&2, Row>) -> IO(List<&2, Row>):
  match left:
    case Zero{}: IO.pure(List<&2, Row>, rows)
    case Succ{n}:
      do IO<List<&2, Row>>:
        more : List<&2, Row> <- cases(order(Nat.mod(Nat.sub(i,1n),6n)), s, files, target, i, csv, rows)
        rounds(n, Nat.add(i,1n), s, files, target, csv, more)

def times(xs: List<&2, Row>, +label: String, +compile: Bool) -> List<&2, Nat>:
  match xs:
    case Nil{}: []
    case Row{k, c, h} <> rest:
      +tail = times(rest, label, compile)
      Text.choose(List<&2, Nat>, String.eq(k,label), Text.choose(Nat, compile, c, h) <> tail, tail)

def at(xs: List<&2, Nat>, index: Nat) -> Nat:
  Maybe.default(&2, Nat, List.get(&2, Nat, xs, index), 0n)

def median(+sorted: List<&2, Nat>, +n: Nat) -> Nat:
  Nat.div(Nat.add(at(sorted, Nat.div(n,2n)), at(sorted, Nat.div(Nat.sub(n,1n),2n))),2n)

def report(+rows: List<&2, Row>, +label: String, target: String) -> IO(Unit):
  +http = List.sort(~Nat, ~Nat.is_le, times(rows,label,False{}))
  +n = List.length(&2, Nat, http)
  compile = List.sort(~Nat, ~Nat.is_le, times(rows,label,True{}))
  IO.print(target ++ " " ++ label ++ " n=" ++ Nat.show(n) ++ " median compile " ++ ms(median(compile,n)) ++ " ms, median HTTP " ++
    ms(median(http,n)) ++ " ms [" ++ ms(at(http,0n)) ++ ", " ++ ms(at(http,Nat.sub(n,1n))) ++ "]")

def run(+s: O.Server, +tmp: String, +target: String, options: Options) -> IO(Unit):
  O.Server{+base, _, _, _} = s
  Options{_, n, csv} = options
  +app = tmp ++ "/examples/canonical/Web"
  do IO<Unit>:
    start : Nat <- IO.now()
    _ : Observation <- await_response(s, 0n, "/api/articles", Column{"id","probe"}, start, 1800000n)
    health : Maybe<&2, String> <- O.fetch(base, "/healthz")
    login : Maybe<&2, String> <- O.fetch(base, "/login")
    Probe.expect(O.page(health, "/healthz", "ok") && O.page(login,"/login","<h1>Sign in</h1>"), "Unexpected initial Journal pages")
    +controller : String <- Host.read(app ++ "/Controller/Health/Check.bend")
    +view : String <- Host.read(app ++ "/View/Account.bsx")
    Probe.expect(F.unique(F.after_first(controller,"Health200{\"ok\"}"),"Health200{\"ok\"}") &&
      F.unique(F.after_first(view,"<h1>Sign in</h1>"),"<h1>Sign in</h1>"), "Missing benchmark fixture markers")
    +rows : List<&2, Row> <- rounds(n, 1n, s, Files{tmp,controller,view}, target, csv, [])
    report(rows, "controller", target)
    report(rows, "view", target)
    report(rows, "schema", target)
