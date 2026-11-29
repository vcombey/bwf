import Base
import ./Source.bend as Source
import ./Package.bend as Package
import ./Link.bend as Link
import ./Overlay.bend as Overlay
import ./Checker.bend as Checker
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex

def change(before: String, +after: String, destination: String, writing: Bool) -> IO(Unit):
  match writing:
    case False{}: IO.write(after)
    case True{}: Lex.select(IO(Unit), String.eq(before, after), _ => do IO<Unit>: return Unit{},
      _ => Host.write(destination, after))

def process_file(+path: String, snapshot: String, modules: Source.Modules, writing: Bool) -> IO(Unit):
  do IO<Unit>:
    +text : String <- Host.read(snapshot)
    updated : String <- Source.adapted(path, text, modules)
    change(text, updated, path, writing)

def files(paths: List<&2, String>, +modules: Source.Modules) -> IO(Unit):
  match paths:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case SNil{} <> rest: files(rest, modules)
    case +path <> rest:
      do IO<Unit>:
        process_file(path, path, modules, True{})
        files(rest, modules)

def stage(root: String, modules: Source.Modules) -> IO(Unit):
  do IO<Unit>:
    files_list : String <- Host.run("find", [root, "-name", "*.bend", "-type", "f", "-print0"])
    files(String.split(files_list, Chr{0}), modules)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "source" <> source <> snapshot <> html <> sql <> transport <> Nil{}:
      process_file(source, snapshot, Source.Modules{html, sql, transport}, False{})
    case _ <> "stage" <> root <> html <> sql <> transport <> Nil{}:
      stage(root, Source.Modules{html, sql, transport})
    case _ <> "package" <> root <> store <> "modern" <> Nil{}: Package.project(root, store, True{})
    case _ <> "package" <> root <> store <> "legacy" <> Nil{}: Package.project(root, store, False{})
    case _ <> "link" <> stage <> targets <> Nil{}: Link.imports(stage, targets)
    case _ <> "bun-base" <> compiler <> version <> Nil{}: Overlay.build(compiler, version)
    case _ <> "checker" <> compiler <> patch <> version <> Nil{}: Checker.setup(compiler, patch, version)
    case _: IO.die(Unit, 1, "Expected source, stage, package, link, bun-base or checker")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
