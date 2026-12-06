import Base
import ../Tooling/Host.bend as Host
import ../Tooling/Project.bend as Project
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def tailwind_package(specifier: String & String) -> Bool:
  (+name, _) = specifier
  String.eq(name, "tailwindcss") ||
    (String.starts_with(name, "tailwindcss/") && Nat.is_gt(String.length(name), 12n))

def tailwind_specifier(specifier: String) -> Bool:
  match specifier:
    case SCon{'"', rest}:
      tailwind_package(Text.split_first(rest, '"'))
    case SCon{'\'', rest}:
      tailwind_package(Text.split_first(rest, '\''))
    case _: False{}

def tailwind_directive(rest: String) -> Bool:
  match rest:
    case SNil{}: False{}
    case SCon{c, remaining}: Char.is_space(c) && tailwind_specifier(String.trim_start(remaining))

def tailwind_line(line: String) -> Bool:
  +directive = Lex.text(Lex.rest(Lex.token(Lex.Cursor{line, 0n}, Lex.Horizontal{})))
  String.starts_with(directive, "@import") && tailwind_directive(String.drop(directive, 7n))

def after_line(parts: String & String) -> String:
  (_, remaining) = parts
  remaining

@unsafe
def tailwind_import(+source: String) -> Bool:
  match source:
    case SNil{}: False{}
    case _:
      Lex.select(Bool, tailwind_line(source), _ => True{},
        _ => tailwind_import(after_line(Text.split_first(source, '\n'))))

def with_tailwind(-A: Type, found: Bool, yes: Unit -> IO(A), no: Unit -> IO(A)) -> IO(A):
  match found:
    case True{}: yes(Unit{})
    case False{}: no(Unit{})

@unsafe
def find_tailwind(+path: String, +directory: String) -> IO(String):
  +cli = directory ++ "/node_modules/.bin/tailwindcss"
  +parent = Host.parent(directory)
  do IO<String>:
    found : Bool <- Host.is_file(cli)
    with_tailwind(String, found,
      _ => Host.run(cli, ["--input", path, "--minify", "--cwd", directory]),
      _ => with_tailwind(String, String.eq(parent, directory),
        _ => IO.die(String, 1, path ++ ": Tailwind CLI not installed. Run npm ci in the project root."),
        _ => find_tailwind(path, parent)))

def stylesheet(+path: String) -> IO(String):
  do IO<String>:
    +contents : String <- Host.read(path)
    with_tailwind(String, tailwind_import(contents),
      _ => find_tailwind(path, Host.parent(path)), _ => do IO<String>: return contents)

def publish(+root: String, +directory: String, css: String, +framework: String) -> IO(Unit):
  +output = root ++ "/static"
  do IO<Unit>:
    Host.command("cp", ["--", root ++ "/node_modules/htmx.org/dist/htmx.min.js", framework ++ "/src/Bwf/bwf-htmx.mjs", directory])
    Host.command("cp", ["--", root ++ "/node_modules/morphdom/dist/morphdom-esm.js", directory ++ "/morphdom.mjs"])
    Host.command("cp", ["--", framework ++ "/src/Bwf/bwf-auto-refresh.mjs", directory ++ "/bwf-auto-refresh.mjs"])
    Host.write(directory ++ "/app.css", css)
    Host.command("cp", ["--", root ++ "/node_modules/marked/lib/marked.esm.js", directory ++ "/marked.mjs"])
    Host.command("cp", ["--", root ++ "/node_modules/dompurify/dist/purify.es.mjs", directory ++ "/purify.mjs"])
    Host.command("mv", ["-f", "--", directory ++ "/app.css", output ++ "/app.css"])
    Host.command("mv", ["-f", "--", directory ++ "/marked.mjs", output ++ "/marked.mjs"])
    Host.command("mv", ["-f", "--", directory ++ "/purify.mjs", output ++ "/purify.mjs"])
    Host.command("mv", ["-f", "--", directory ++ "/htmx.min.js", directory ++ "/bwf-htmx.mjs", output])
    Host.command("mv", ["-f", "--", directory ++ "/morphdom.mjs", output ++ "/morphdom.mjs"])
    Host.command("mv", ["-f", "--", directory ++ "/bwf-auto-refresh.mjs", output ++ "/bwf-auto-refresh.mjs"])
    Host.command("rmdir", ["--", directory])

def build(+root: String, source: String, framework: String) -> IO(Unit):
  do IO<Unit>:
    css : String <- stylesheet(source)
    Host.command("mkdir", ["-p", "--", root ++ "/static"])
    temporary : String <- IO.try(String, Host.temporary_directory(root ++ "/static/.tailwind-"))
    publish(root, temporary, css, framework)

def publish_swagger(+root: String, +dist: String, framework: String) -> IO(Unit):
  +output = root ++ "/static/swagger-ui"
  do IO<Unit>:
    Host.command("mkdir", ["-p", "--", output])
    +temporary : String <- IO.try(String, Host.temporary_directory(root ++ "/static/.swagger-ui-"))
    Host.command("cp", ["--", dist ++ "/swagger-ui.css", dist ++ "/swagger-ui-bundle.js",
      dist ++ "/swagger-ui-bundle.js.LICENSE.txt", dist ++ "/LICENSE", dist ++ "/NOTICE",
      framework ++ "/src/Bwf/swagger-ui-init.js", temporary])
    Host.command("mv", ["-f", "--", temporary ++ "/swagger-ui.css", temporary ++ "/swagger-ui-bundle.js",
      temporary ++ "/swagger-ui-bundle.js.LICENSE.txt", temporary ++ "/LICENSE", temporary ++ "/NOTICE",
      temporary ++ "/swagger-ui-init.js", output])
    Host.command("rmdir", ["--", temporary])

def swagger_assets(+root: String, framework: String) -> IO(Unit):
  +swagger = root ++ "/node_modules/swagger-ui-dist"
  do IO<Unit>:
    installed : Bool <- Host.is_file(swagger ++ "/swagger-ui.css")
    Lex.select(IO(Unit), installed, _ => publish_swagger(root, swagger, framework), _ => do IO<Unit>: return Unit{})

def ui_sdk_assets(+root: String) -> IO(Unit):
  +package = root ++ "/node_modules/@ui-sdk/web"
  +browser = package ++ "/browser"
  +output = root ++ "/static/ui-sdk"
  do IO<Unit>:
    installed : Bool <- Host.is_file(browser ++ "/web.js")
    Lex.select(IO(Unit), installed, _ =>
      do IO<Unit>:
        Host.command("mkdir", ["-p", "--", output])
        Host.command("cp", ["-R", "--", browser ++ "/web", output])
        Host.command("cp", ["--", browser ++ "/web.js", package ++ "/LICENSE", output]),
      _ => do IO<Unit>: return Unit{})

def emit(path: String) -> IO(Unit):
  do IO<Unit>:
    css : String <- stylesheet(path)
    IO.write(css)

def publish_htmx(+root: String, framework: String) -> IO(Unit):
  +source = root ++ "/node_modules/htmx.org/dist/htmx.min.js"
  +output = root ++ "/static"
  do IO<Unit>:
    installed : Bool <- Host.is_file(source)
    Lex.select(IO(Unit), installed, _ =>
      do IO<Unit>:
        Host.command("mkdir", ["-p", "--", output])
        +temporary : String <- IO.try(String, Host.temporary_directory(output ++ "/.htmx-"))
        Host.command("cp", ["--", source, framework ++ "/src/Bwf/bwf-htmx.mjs", temporary])
        Host.command("cp", ["--", root ++ "/node_modules/morphdom/dist/morphdom-esm.js", temporary ++ "/morphdom.mjs"])
        Host.command("mv", ["-f", "--", temporary ++ "/htmx.min.js", temporary ++ "/bwf-htmx.mjs", temporary ++ "/morphdom.mjs", output])
        Host.command("rmdir", ["--", temporary]),
      _ => do IO<Unit>: return Unit{})

def assets(+framework: String) -> IO(Unit):
  do IO<Unit>:
    +root : String <- Project.root(framework)
    +source : String = root ++ "/tailwind/app.css"
    found : Bool <- Host.is_file(source)
    with_tailwind(Unit, found, _ => build(root, source, framework), _ => publish_htmx(root, framework))
    swagger_assets(root, framework)
    ui_sdk_assets(root)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "stylesheet" <> file <> Nil{}: emit(file)
    case _ <> "build" <> root <> Nil{}: assets(root)
    case _ <> "htmx" <> +root <> Nil{}: publish_htmx(root, root)
    case _ <> "swagger" <> +root <> Nil{}: swagger_assets(root, root)
    case _: IO.die(Unit, 1, "Expected stylesheet PATH, build ROOT, htmx ROOT, or swagger ROOT")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
