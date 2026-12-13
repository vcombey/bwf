import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Expected is Data:
  Pass{cache: String, output: String}
  Replay{output: String}
  Error{diagnostic: String}

type Paths is Data:
  Paths{compiler: String, entry: String, cached: String, stock: String}

def cache_status(framework: Json.Json, hit: Bool) -> String:
  match framework:
    case Json.Number{"0"}: "uncached"
    case _: Text.choose(String, hit, "reused", "primed")

def cache_state(+reply: Json.Json) -> String:
  cache_status(Doc.get(reply, "framework"), Doc.truth(Doc.get(reply, "hit")))

def positive(count: Json.Json) -> Bool:
  match count:
    case Json.Number{n}: Bool.not(String.eq(n,"0"))
    case _: False{}

def accepted(+status: String, +body: String, +reply: Json.Json, code: U32, log: String, cached: String, stock: String) -> IO(Unit):
  +failure = Doc.text(Doc.get(reply, "error"))
  do IO<Unit>:
    Probe.expect(String.is_empty(failure) && U32.is_eq(code, 0) && String.eq(cache_state(reply), status),
      "Expected " ++ status ++ ": " ++ failure ++ log)
    cached_result : String <- Host.run("bun", [cached])
    stock_result : String <- Host.run("bun", [stock])
    Probe.expect(String.eq(String.trim(cached_result), body) && String.eq(String.trim(stock_result), body),
      "Compiled program output differed from " ++ body)

def verify(want: Expected, +reply: Json.Json, code: U32, log: String, cached: String, stock: String) -> IO(Unit):
  match want:
    case Replay{output}:
      do IO<Unit>:
        Probe.expect(positive(Doc.get(reply,"application")), "Expected an unchanged application declaration to be reused")
        accepted("reused",output,reply,code,log,cached,stock)
    case Error{+name}:
      +failure = Doc.text(Doc.get(reply, "error"))
      Probe.expect(Bool.not(U32.is_eq(code, 0)) && String.contains(failure, name) &&
      String.contains(log, name), "Expected both compilers to reject " ++ name ++ ": " ++ failure)
    case Pass{+status, +body}:
      accepted(status,body,reply,code,log,cached,stock)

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

def dependencies(+paths: Paths, +scratch: String, +entry: String) -> IO(Unit):
  +part = scratch ++ "/Part.bend"
  +module : String = "import Base\ndef title() -> String:\n  \"A\"\n"
  +main : String = "import Base\nimport ./Part.bend as P\ndef identity(~A: Type, x: A) -> A:\n  x\ndef main() -> IO(Unit):\n  IO.print(identity(String, P.title()))\n"
  +changed = Probe.replace(module,"\"A\"","\"B\"")
  do IO<Unit>:
    Host.write(part,module)
    Host.write(entry,main)
    check(paths,Pass{"primed","A"})
    Host.write(part,changed)
    check(paths,Replay{"B"})
    Host.write(part,"import Base\ndef title() -> U32:\n  2\n")
    check(paths,Error{"main"})
    Host.write(part,module)
    check(paths,Replay{"A"})
    # Insertions before existing callers must be checked, even if unused.
    Host.write(part,module ++ "def added() -> String:\n  1\n")
    check(paths,Error{"added"})
    Host.write(part,changed ++ "def added() -> String:\n  title()\n")
    check(paths,Replay{"B"})
    Host.write(part,Probe.replace(module,"title","renamed"))
    check(paths,Error{"title"})
    Host.write(entry,Probe.replace(main,"P.title","P.renamed"))
    check(paths,Pass{"reused","A"})
    Host.write(part,"import Base\n")
    check(paths,Error{"renamed"})
    Host.write(part,changed)
    Host.write(entry,main)
    check(paths,Pass{"reused","B"})
    Host.write(part,"import Base\ndef Label() -> Type:\n  String\n")
    Host.write(entry,"import Base\nimport ./Part.bend as P\ndef title() -> P.Label:\n  \"type alias\"\ndef main() -> IO(Unit):\n  IO.print(title())\n")
    check(paths,Pass{"reused","type alias"})
    # The type of Label is unchanged. Its reduction was used to check title.
    Host.write(part,"import Base\ndef Label() -> Type:\n  U32\n")
    check(paths,Error{"title"})
    Host.write(part,"import Base\ndef Label() -> Type:\n  String\n")
    check(paths,Pass{"reused","type alias"})
    IO.print("PASS changed dependency, specialization, signature, rename, removal and rollback agree with stock")

def emission(+paths: Paths, +scratch: String, +entry: String) -> IO(Unit):
  +part = scratch ++ "/Part.bend"
  +head : String = "import Base\nimport ./Part.bend as P\ndef invoke() -> String:\n  P.select()(\"argument\")\ndef main() -> IO(Unit):\n  IO.print(invoke())\n"
  +module : String = "import Base\ndef fixed(x: String) -> String:\n  \"fixed\"\ndef select() -> String -> String:\n  "
  +loop : String = "import Base\n@unsafe\ndef count(n: U32) -> String:\n  match n:\n    case 0: \"done\"\n    case _: count(U32.sub(n,1))\n"
  do IO<Unit>:
    Host.write(entry,head)
    Host.write(part,module ++ "x => x\n")
    check(paths,Pass{"reused","argument"})
    # Same type but different inferred arity. The caller is in another module.
    Host.write(part,module ++ "fixed\n")
    check(paths,Replay{"fixed"})
    Host.write(part,module ++ "x => x\n")
    check(paths,Replay{"argument"})
    Host.write(entry,Probe.replace(head,"P.select()(\"argument\")","P.count(5)"))
    Host.write(part,loop)
    check(paths,Pass{"reused","done"})
    Host.write(part,Probe.replace(loop,"count(U32.sub(n,1))","\"stopped\""))
    check(paths,Replay{"stopped"})
    Host.write(part,loop)
    check(paths,Replay{"done"})
    IO.print("PASS changed runtime arity and tail recursion agree with stock")

def layout(+paths: Paths, scratch: String, +entry: String) -> IO(Unit):
  +part = scratch ++ "/Part.bend"
  +head : String = "import Base\nimport ./Part.bend as P\ndef label(row: P.Row) -> String:\n  P.Row{value} = row\n  value\ndef main() -> IO(Unit):\n  IO.print(label(P.row()))\n"
  do IO<Unit>:
    Host.write(entry,head)
    Host.write(part,"import Base\ntype Row is Data:\n  Row{value: String}\ndef row() -> Row:\n  Row{\"before\"}\n")
    check(paths,Pass{"reused","before"})
    Host.write(part,"import Base\ntype Row is Data:\n  Row{other: String, value: String}\ndef extra() -> String:\n  \"after\"\ndef row() -> Row:\n  Row{\"unused\",extra()}\n")
    check(paths,Error{"label"})
    Host.write(entry,Probe.replace(head,"Row{value}","Row{_,value}"))
    check(paths,Pass{"reused","after"})
    IO.print("PASS record layout change rejects stale callers and agrees with stock after repair")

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
    dependencies(paths,scratch,entry)
    emission(paths,scratch,entry)
    layout(paths,scratch,entry)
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
