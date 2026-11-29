import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Options is Data:
  Options{target: String, controller: Bool, package: Bool, cache: Bool}

def flags(args: List<String>, target: String, ctrl: Bool, pkg: Bool, cache: Bool) -> IO(Options):
  match args:
    case Nil{}:
      do IO<Options>:
        return Options{target, ctrl, pkg, cache}
    case "--target" <> +value <> rest:
      do IO<Options>:
        Probe.expect(String.eq(value, "js") || String.eq(value, "native"), "Expected --target js or native")
        flags(rest, value, ctrl, pkg, cache)
    case "--framework-package" <> rest: flags(rest, target, ctrl, True{}, cache)
    case "--no-typecheck-cache" <> rest: flags(rest, target, ctrl, pkg, False{})
    case "--controller" <> rest: flags(rest, target, True{}, pkg, cache)
    case _: IO.die(Options, 1, "Expected --controller, --target, --framework-package or --no-typecheck-cache")

def after_first(text: String, +pattern: String) -> Maybe<&2, String>:
  match text:
    case SNil{}: None{}
    case SCon{+c, +rest}:
      Lex.select(Maybe<&2, String>, String.starts_with(SCon{c, rest}, pattern),
        _ => Some{String.drop(SCon{c, rest}, String.length(pattern))}, _ => after_first(rest, pattern))

def unique(found: Maybe<&2, String>, pattern: String) -> Bool:
  match found:
    case None{}: False{}
    case Some{tail}: Bool.not(String.contains(tail, pattern))

def edit(path: String, +source: String, +pattern: String, replacement: String) -> IO(Unit):
  do IO<Unit>:
    Probe.expect(unique(after_first(source, pattern), pattern), "Expected exactly one fixture marker " ++ pattern)
    Host.write(path, Probe.replace(source, pattern, replacement))

def free_port() -> IO(Result<&1, &1, U32 & String, U32>):
  import "../JournalSmoke/port.c"

def setup(+root: String, +tmp: String, options: Options) -> IO(Unit):
  Options{target, _, pkg, cache} = options
  +chains = root ++ "/.bwf/toolchains"
  +entry = tmp ++ "/main.bend"
  do IO<Unit>:
    Host.command("mkdir", ["-p", tmp ++ "/examples", tmp ++ "/.bwf"])
    Host.command("cp", ["-R", root ++ "/examples/canonical", tmp ++ "/examples/"])
    Host.command("cp", ["-R", root ++ "/libs", root ++ "/src", root ++ "/scripts", root ++ "/static",
                         root ++ "/tailwind", root ++ "/main.bend", tmp])
    Host.command("ln", ["-s", root ++ "/node_modules", tmp ++ "/node_modules"])
    # This tool uses the pinned compiler, so the fixture can share the installed toolchain.
    Host.command("ln", ["-s", chains, tmp ++ "/.bwf/toolchains"])
    Host.command("ln", ["-s", root ++ "/.bwf/tools", tmp ++ "/.bwf/tools"])
    port : U32 <- IO.try(U32, free_port())
    +number : String = U32.show(port)
    text : String <- Host.read(entry)
    edit(entry, text, "serve(18088)", "serve(" ++ number ++ ")")
    Host.write(tmp ++ "/port", number)
    Host.write(tmp ++ "/flags", "--target\n" ++ target ++ "\n" ++ Text.choose(String, pkg, "--framework-package\n", "") ++
      Text.choose(String, cache, "", "--no-typecheck-cache\n"))
    start : Nat <- IO.now()
    Host.write(tmp ++ "/started", Nat.show(start))
