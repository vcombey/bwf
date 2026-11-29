import Base
import ../Tooling/Hash.bend as Hash
import ./Package.bend as Package
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex

type Parts is Data:
  Parts{lines: List<&2, String>, replacements: U32}

def original() -> List<&2, String>:
  ["def List.length(a, -A: Kind(a), xs: List<a, A>) -> Nat:",
   "  match xs:", "    case Nil{}:", "      0n", "    case h <> t:", "      1n+List.length(a, A, t)"]

def replacement() -> List<&2, String>:
  ["def List.length.go(a, -A: Kind(a), xs: List<a, A>, n: Nat) -> Nat:",
   "  match xs:", "    case Nil{}: n", "    case h <> t: List.length.go(a, A, t, (n+1n : Nat))", "",
   "def List.length(a, -A: Kind(a), xs: List<a, A>) -> Nat:", "  List.length.go(a, A, xs, 0n)"]

def starts(expected: List<&2, String>, actual: List<&2, String>) -> Bool:
  match expected actual:
    case Nil{} _: True{}
    case a <> rest b <> tail: String.eq(a, b) && starts(rest, tail)
    case _ _: False{}

def prepend(prefix: List<&2, String>, result: Parts, extra: U32) -> Parts:
  match result:
    case Parts{lines, count}: Parts{List.append(&2, String, prefix, lines), U32.add(count, extra)}

@unsafe
def patch(+source: List<&2, String>) -> Parts:
  match source:
    case Nil{}: Parts{[], 0}
    case head <> tail:
      Lex.select(Parts, starts(original(), source),
        _ => prepend(replacement(), patch(List.drop(&2, String, source, 6n)), 1),
        _ => prepend([head], patch(tail), 0))

def symlink(+name: String, release: String, destination: String) -> IO(Unit):
  match name:
    case "base.bend":
      do IO<Unit>:
        return Unit{}
    case _: Host.command("ln", ["-s", "--", "../../" ++ release ++ "/bend2/" ++ name, destination ++ "/" ++ name])

def entries(names: List<&2, String>, +release: String, +destination: String) -> IO(Unit):
  match names:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case name <> rest:
      do IO<Unit>:
        symlink(name, release, destination)
        entries(rest, release, destination)

def size_status(code: U32, temporary: String, executable: String) -> IO(Unit):
  match code:
    case 0:
      do IO<Unit>:
        return Unit{}
    case _:
      do IO<Unit>:
        available : Bool <- Host.executable(executable)
        Package.discard(temporary)
        Lex.select(IO(Unit), available, _ => do IO<Unit>: return Unit{},
          _ => IO.die(Unit, code, "Could not install the Bun compiler overlay"))

def layout(compiler: String, +release_dir: String, +release_name: String, +destination: String, base: String) -> IO(Unit):
  +directory = Host.parent(destination)
  do IO<Unit>:
    +temporary : String <- IO.try(String, Host.temporary_directory(directory ++ "/.bun-compiler-"))
    +lib : String = temporary ++ "/bend2"
    Host.command("mkdir", ["-p", "--", temporary ++ "/bin", lib])
    Host.command("ln", ["--", compiler, temporary ++ "/bin/bend"])
    present : List<&2, String> <- Host.directory_names(release_dir ++ "/bend2")
    entries(present, release_name, lib)
    Host.write(lib ++ "/base.bend", base)
    code : U32 <- Package.rename(temporary, destination)
    size_status(code, temporary, destination ++ "/bin/bend")

def completed(exists: Bool, compiler: String, release_dir: String, release_name: String,
              destination: String, +executable: String, base: String) -> IO(Unit):
  match exists:
    case True{}: IO.print(executable)
    case False{}:
      do IO<Unit>:
        layout(compiler, release_dir, release_name, destination, base)
        IO.print(executable)

def prepare(compiler: String, +release_dir: String, +release_name: String, +base: String) -> IO(Unit):
  do IO<Unit>:
    hash : String <- Hash.digest(base, 64n)
    +destination : String = Host.parent(release_dir) ++ "/" ++ release_name ++ "-js-" ++ String.take(hash, 16n)
    +executable : String = destination ++ "/bin/bend"
    exists : Bool <- Host.executable(executable)
    completed(exists, compiler, release_dir, release_name, destination, executable, base)

def install(compiler: String, release_dir: String, release_name: String, result: Parts) -> IO(Unit):
  match result:
    case Parts{lines, 1}: prepare(compiler, release_dir, release_name, String.join(lines, "\n"))
    case _: IO.die(Unit, 1, "Check the JS List.length adaptation against the installed Bend release")

def build(+compiler: String, release_name: String) -> IO(Unit):
  +release_dir = Host.parent(Host.parent(compiler))
  do IO<Unit>:
    source : String <- Host.read(release_dir ++ "/bend2/base.bend")
    install(compiler, release_dir, release_name, patch(String.lines(source)))
