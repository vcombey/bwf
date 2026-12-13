import Base
import ../Probe.bend as Probe
import ../../libs/json/Json.bend as Json
import ../../libs/http/Text.bend as Text
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonIO.bend as JsonIO

def greeting() -> String:
  ".input {$name :string}\n{{Bonjour {$name}}}"

def messages(named_count: String) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  [
    ("count_items", Json.Str{".input {$count :integer}\n.match $count\none {{one}}\nfew {{few}}\nmany {{many}}\n0 {{zero exactly}}\n* {{{$count} other}}"}),
    ("number", Json.Str{".input {$count :integer}\n{{{$count}}}"}),
    ("named_count", Json.Str{named_count})
  ]

def locale(greet: Maybe<&2, String>, named_count: String) -> Json.Json:
  match greet:
    case None{}: Json.Obj{messages(named_count)}
    case Some{pattern}: Json.Obj{("greet", Json.Str{pattern}) <> messages(named_count)}

def catalog(french_greet: Maybe<&2, String>) -> String:
  +greet = {Some{greeting()} : Maybe<&2, String>}
  +named : String = ".input {$count :integer}\n.input {$name :string}\n{{{$count} pour {$name}}}"
  JsonIO.encode(Json.Obj{[
    ("default", Json.Str{"en"}),
    ("locales", Json.Obj{[
      ("en", locale(greet, ".input {$name :string}\n.input {$count :integer}\n{{{$name} ({$count})}}")),
      ("fr", locale(french_greet, named)),
      ("pl", locale(greet, named)),
      ("hi", locale(greet, named)),
      ("ar-EG", locale(greet, named))
    ]})
  ]})

def compile(+root: String, scratch: String, mode: String, target: String, artifact: String) -> IO(U32 & (String & String)):
  Probe.command(root ++ "/scripts/bwf-compile", [root, mode, scratch ++ "/main.bend", artifact, target, "0", "0"], "")

def output(program: String, args: List<String>) -> IO(String):
  do IO<String>:
    result : U32 & (String & String) <- Probe.command(program, args, "")
    Host.process_result(result)

def expected_output() -> String:
  "zero exactly\none\nfew\nmany\nmany\n1 234 567\n12,34,56,789\n١٬٢٣٤\nBonjour \"<&>\n3 pour Ada\nfr\nen\nen\n"

def rebuild(+root: String, +scratch: String, valid: String, +artifact: String) -> IO(Unit):
  do IO<Unit>:
    Host.write(scratch ++ "/messages.mf2.json", Probe.replace(valid, "Bonjour", "Salut"))
    built : U32 & (String & String) <- compile(root, scratch, "compile", "native", artifact)
    _ : String <- Host.process_result(built)
    +updated : String <- output(artifact, [])
    Probe.expect(String.eq(updated, Probe.replace(expected_output(), "Bonjour", "Salut")), "Native build served stale translations: " ++ updated)

def render(+root: String, +scratch: String, +valid: String, +target: String) -> IO(Unit):
  +is_js = String.eq(target, "js")
  +artifact = scratch ++ Text.choose(String, is_js, "/app.js", "/app")
  +messages = scratch ++ "/messages.mf2.json"
  do IO<Unit>:
    Host.write(messages, valid)
    built : U32 & (String & String) <- compile(root, scratch, "compile", target, artifact)
    _ : String <- Host.process_result(built)
    Host.command("unlink", [messages])
    +rendered : String <- Text.choose(IO(String), is_js, output("bun", [artifact]), output(artifact, []))
    Probe.expect(String.eq(rendered, expected_output()), "Unexpected MF2 output (" ++ target ++ "): " ++ rendered)
    Text.choose(IO(Unit), is_js, do IO<Unit>: return Unit{}, rebuild(root, scratch, valid, artifact))
    IO.print("PASS MF2 rendering without the source catalog (" ++ target ++ ")")

def rejected(result: U32 & (String & String), +expected: String) -> IO(Unit):
  (code, (out, err)) = result
  +diagnostic = out ++ err
  Probe.expect(U32.is_ne(code, 0) && String.contains(diagnostic, expected), "Expected MF2 diagnostic " ++ expected ++ ", got:\n" ++ diagnostic)

def bad_catalogs(+root: String, +scratch: String, cases: List<&2, Sigma<&2, &2, Maybe<&2, String>, _ => String>>) -> IO(Unit):
  match cases:
    case Nil{}: do IO<Unit>: return Unit{}
    case (greet, expected) <> rest:
      do IO<Unit>:
        Host.write(scratch ++ "/messages.mf2.json", catalog(greet))
        result : U32 & (String & String) <- compile(root, scratch, "check", "native", "")
        rejected(result, expected)
        bad_catalogs(root, scratch, rest)

def bad_calls(+root: String, +scratch: String, cases: List<&2, Sigma<&2, &2, String, _ => String>>) -> IO(Unit):
  match cases:
    case Nil{}: do IO<Unit>: return Unit{}
    case (call, expected) <> rest:
      do IO<Unit>:
        Host.write(scratch ++ "/main.bend", "import Base\nimport ./messages.mf2.json as M\n\ndef main() -> IO(Unit):\n  IO.print(" ++ call ++ ")\n")
        result : U32 & (String & String) <- compile(root, scratch, "check", "native", "")
        rejected(result, expected)
        bad_calls(root, scratch, rest)

def check(+root: String, +scratch: String, +valid: String) -> IO(Unit):
  +messages = scratch ++ "/messages.mf2.json"
  do IO<Unit>:
    bad_catalogs(root, scratch, [
      (None{}, "fr: greet: missing message"),
      (Some{".input {$person :string}\n{{{$person}}}"}, "fr: greet: missing input $name"),
      (Some{".input {$name :integer}\n{{{$name}}}"}, "$name must remain :string"),
      (Some{".input {$name :string}\n{{{$other}}}"}, "Undeclared input $other"),
      (Some{".input {$name :string}\n{{Broken"}, "fr: greet:"),
      (Some{".input {$name :string style=anything}\n{{{$name}}}"}, "without options")
    ])
    Host.write(messages, Probe.replace(valid, "\"en\":{\"greet\":", "\"en\":{\"greet\":\"duplicated\",\"greet\":"))
    duplicate : U32 & (String & String) <- compile(root, scratch, "check", "native", "")
    rejected(duplicate, "duplicate key greet")
    Host.write(messages, valid)
    bad_calls(root, scratch, [
      ("M.count_items(M.Fr{}, \"3\")", "Nat"),
      ("M.count_items(M.Fr{})", "String"),
      ("M.translate(M.Fr{}, M.MissingKey{})", "MissingKey"),
      ("M.translate(M.Fr{}, M.CountItems{\"3\"})", "Nat"),
      ("M.translate(\"fr\", M.CountItems{3n})", "Locale"),
      ("M.absent_message(M.Fr{})", "absent_message")
    ])
    IO.print("PASS MF2 catalog and Bend call diagnostics")

def render_targets(targets: List<String>, +root: String, +scratch: String, +valid: String) -> IO(Unit):
  match targets:
    case "js" <> Nil{}: render(root, scratch, valid, "js")
    case "native" <> Nil{}: render(root, scratch, valid, "native")
    case Nil{}:
      do IO<Unit>:
        render(root, scratch, valid, "js")
        render(root, scratch, valid, "native")
    case _: IO.die(Unit, 2, "Expected js or native")

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> +scratch <> targets:
      +valid = catalog(Some{greeting()})
      do IO<Unit>:
        source : String <- Host.read(root ++ "/tests/I18n/Render.bend.in")
        Host.write(scratch ++ "/main.bend", source)
        render_targets(targets, root, scratch, valid)
        check(root, scratch, valid)
    case _: IO.die(Unit, 2, "Expected Bwf root and scratch directory")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
