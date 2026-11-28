import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Expected is Data:
  Pass{cache: String, output: String}
  Error{diagnostic: String}

type Paths is Data:
  Paths{compiler: String, entry: String, cached: String, stock: String}

def cache_status(framework: Json.Json, hit: Bool) -> String:
  match framework:
    case Json.Number{"0"}: "uncached"
    case _: Text.choose(String, hit, "reused", "primed")

def cache_state(+reply: Json.Json) -> String:
  cache_status(Doc.get(reply, "framework"), Doc.truth(Doc.get(reply, "hit")))

def verify(want: Expected, +reply: Json.Json, code: U32, log: String, cached: String, stock: String) -> IO(Unit):
  match want:
    case Error{+name}:
      +failure = Doc.text(Doc.get(reply, "error"))
      Probe.expect(Bool.not(U32.is_eq(code, 0)) && String.contains(failure, name) &&
      String.contains(log, name), "Expected both compilers to reject " ++ name ++ ": " ++ failure)
    case Pass{+status, +body}:
      +failure = Doc.text(Doc.get(reply, "error"))
      do IO<Unit>:
        Probe.expect(String.is_empty(failure) && U32.is_eq(code, 0) && String.eq(cache_state(reply), status),
          "Expected " ++ status ++ ": " ++ failure ++ log)
        cached_result : String <- Host.run("bun", [cached])
        stock_result : String <- Host.run("bun", [stock])
        Probe.expect(String.eq(String.trim(cached_result), body) && String.eq(String.trim(stock_result), body),
          "Compiled program output differed from " ++ body)

def compare(want: Expected, +reply: Json.Json, reference: U32 & (String & String), cached: String, stock: String) -> IO(Unit):
  (code, (stdout, stderr)) = reference
  verify(want, reply, code, stdout ++ stderr, cached, stock)

def line(pair: File & Result<&1, &1, U32 & String, String>) -> IO(String):
  (file, text) = pair
  do IO<String>:
    File.close(file)
    IO.pass(String, text)

@unsafe
def answer() -> IO(Json.Json):
  do IO<Json.Json>:
    reader : File <- IO.try(File, File.open("/dev/fd/4", "r"))
    row : File & Result<&1, &1, U32 & String, String> <- File.read_line(reader, 8388608)
    +text : String <- line(row)
    Lex.select(IO(Json.Json), String.starts_with(text, "BWF-CHECK "),
      _ => Probe.parse(Json.parse(String.trim(String.drop(text, 10n)))),
      _ => Lex.select(IO(Json.Json), String.is_empty(text), _ => IO.die(Json.Json, 1, "Development checker disconnected"), _ => answer()))

def check(paths: Paths, expected: Expected) -> IO(Unit):
  Paths{compiler, +entry, +cached, +stock} = paths
  do IO<Unit>:
    Host.write("/dev/fd/3", "{\"entry\":" ++ Json.quote(entry) ++ ",\"output\":" ++ Json.quote(cached) ++ "}\n")
    reply : Json.Json <- answer()
    reference : U32 & (String & String) <- Probe.command(compiler, [entry, "-o", stock], "")
    compare(expected, reply, reference, cached, stock)

def run(compiler: String, +scratch: String) -> IO(Unit):
  +lib = scratch ++ "/lib/0x33333333333333333333333333333333/Views.bend"
  +entry = scratch ++ "/main.bend"
  +paths : Paths = Paths{compiler, entry, scratch ++ "/app.js", scratch ++ "/stock.js"}
  +source : String = "import Base\nimport 0x33333333333333333333333333333333/Views.bend as V\n"
  +main : String = "def main() -> IO(Unit):\n  IO.print(V.title())\n"
  +app = source ++ main
  +lib_source : String = "import Base\ndef title() -> String:\n  \"first\"\n"
  +edited = Probe.replace(app, "V.title()", "\"edited\"")
  +specialized = source ++ Probe.replace(main, "V.title()", "V.identity(String, V.title())")
  +filled = source ++ "def V.title():\n  \"application\"\n" ++ main
  do IO<Unit>:
    Host.command("mkdir", ["-p", Host.parent(lib)])
    Host.write(lib, lib_source)
    Host.write(entry, app)
    check(paths, Pass{"primed", "first"})
    Host.write(entry, edited)
    check(paths, Pass{"reused", "edited"})
    Host.write(entry, edited ++ "def broken() -> U32:\n  \"bad\"\n")
    check(paths, Error{"broken"})
    Host.write(entry, app)
    check(paths, Pass{"reused", "first"})
    Host.write(lib, Probe.replace(lib_source, "\"first\"", "\"second\""))
    check(paths, Pass{"primed", "second"})
    Host.write(lib, Probe.replace(lib_source, "-> String:", "-> U32:"))
    check(paths, Error{"title"})
    Host.write(lib, lib_source)
    check(paths, Pass{"primed", "first"})
    Host.write(lib, "import Base\ndef title() -> U32:\n  3\n")
    check(paths, Error{"main"})
    Host.write(lib, "import Base\ndef identity(~A: Type, x: A) -> A:\n  x\ndef title() -> String:\n  identity(String, \"library\")\n")
    Host.write(entry, specialized)
    check(paths, Pass{"primed", "library"})
    Host.write(entry, Probe.replace(specialized, "V.title()", "\"new call\""))
    check(paths, Pass{"reused", "new call"})
    Host.write(lib, "import Base\nlaw title:\n  String\n")
    Host.write(entry, filled)
    check(paths, Pass{"uncached", "application"})
    Host.write(entry, Probe.replace(filled, "\"application\"", "42"))
    check(paths, Error{"title"})
    IO.print("PASS stock and cached Bend agree after application errors, framework changes and recovery")

def command(args: List<String>) -> IO(Unit):
  match args:
    case _ <> compiler <> scratch <> Nil{}: run(compiler, scratch)
    case _: IO.die(Unit, 1, "Expected the stock compiler and a scratch directory")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    command(args)
