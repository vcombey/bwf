import Base
import ./Tests.bend as Tests
import ./Commands.bend as C
import ./Options.bend as O
import ../Tooling/Process.bend as Child
import ../Tooling/Project.bend as Project
import ../Tooling/Syntax.bend as Lex

def backend(+root: String, options: O.Options) -> IO(Unit):
  O.Options{+cmd, +entry, +output, +target, +fresh, +pkg, stock, _} = options
  Lex.select(IO(Unit),String.eq(cmd,"dev"),_ => Child.exec([root ++ "/scripts/bwf-dev",root,entry,output,target,C.bit(fresh),C.bit(pkg),C.bit(stock)]),
    _ => C.action(cmd,root,entry,output,target,fresh,pkg))

def test(+root: String, +options: O.Options) -> IO(Unit):
  O.Options{_, entry, _, +target, _, _, _, _} = options
  do IO<Unit>:
    app : String <- Project.root(root)
    Lex.select(IO(Unit), String.is_empty(entry) && String.eq(app,root), _ =>
      do IO<Unit>:
        Child.run([root ++ "/scripts/bend-tool","Assets","build",root])
        Lex.select(IO(Unit), String.eq(target,"js"), _ => Tests.js(root), _ => Tests.native(root)), _ => backend(root,options))

def guide(+root: String) -> IO(Unit):
  +out = root ++ "/build/guide"
  do IO<Unit>:
    Child.run([root ++ "/scripts/bend-tool", "Assets", "htmx", root])
    Child.run([root ++ "/scripts/bend-tool", "Assets", "swagger", root])
    C.compile(root, "compile", "guide/Main.bend", out, "native", False{}, False{})
    Child.run(["node", root ++ "/guide/export-journal.mjs", root ++ "/static/singularity"])
    IO.print("Guide Bwf — http://127.0.0.1:18089")
    C.serve(root, out, "native")

def static_site(+root: String, options: O.Options) -> IO(Unit):
  O.Options{_, entry, output, target, fresh, pkg, _, base_path} = options
  do IO<Unit>:
    app : String <- Project.root(root)
    Child.exec(["node", root ++ "/scripts/static-site.mjs", root, app, entry, output, base_path, C.bit(fresh), C.bit(pkg), target])

def sync_routes(+root: String) -> IO(Unit):
  do IO<Unit>:
    app : String <- Project.root(root)
    Child.run([root ++ "/scripts/bend-tool", "OpenApi", "--sync", root, app])

def route(cmd: String, +root: String, options: O.Options) -> IO(Unit):
  match cmd:
    case "install-compiler": Child.exec([root ++ "/scripts/install-bend", root])
    case "guide": guide(root)
    case "static": static_site(root, options)
    case "sync": sync_routes(root)
    case "test": test(root,options)
    case "migrate": Child.exec([root ++ "/scripts/bwf-migrate"])
    case _: backend(root, options)

def launch(+root: String, +options: O.Options) -> IO(Unit):
  O.Options{cmd, _, _, _, _, _, _, _} = options
  route(cmd, root, options)

def checked(result: O.Parsed, root: String) -> IO(Unit):
  match result:
    case Done{options}: launch(root,options)
    case Fail{message}: IO.die(Unit,2,message ++ "\n" ++ O.help())

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> root <> args:
      +rest = O.copy(args)
      Lex.select(IO(Unit), List.contains(~String, ~String.eq, rest, "--help") || List.contains(~String, ~String.eq, rest, "-h"),
        _ => IO.print(O.help()), _ => checked(O.parse(rest,[]),root))
    case _: IO.die(Unit,2,O.help())

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
