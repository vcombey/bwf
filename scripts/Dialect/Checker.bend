import Base
import ../Tooling/Hash.bend as Hash
import ./Package.bend as Package
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def bend() -> Text.Field:
  Text.Field{"bend.ts", "6b86606fd096cc8322b5e3ffc624dbfeef63ef4c6c5e72d78148fb179d0d26b7"}

def comp() -> Text.Field:
  Text.Field{"comp.ts", "078699d307485cf8fa01260b0590832aff2ff90755fe3d8af55d28a90e33e188"}

def main_script() -> Text.Field:
  Text.Field{"main.ts", "1aabcfdf921a7a0fc971f1982787cbd385afe3441d3e2cc640c8f0e5c0b5630e"}

def safe() -> Text.Field:
  Text.Field{"safe.ts", "9c45b3cec5b931be19036ac447587c7093f86fcf64b09d104f4b657b8555ac21"}

def hash_entries(entries: List<&2, Text.Field>) -> List<&2, String>:
  match entries:
    case Nil{}: []
    case Text.Field{name, digest} <> rest: (Json.quote(name) ++ ": " ++ Json.quote(digest)) <> hash_entries(rest)

def valid(digest: String, expected: String, name: String) -> IO(Unit):
  Lex.select(IO(Unit), String.eq(digest, expected), _ => do IO<Unit>: return Unit{},
    _ => IO.die(Unit, 1, "Bend source checksum mismatch for " ++ name))

def fetch(item: Text.Field, directory: String, version: String) -> IO(Unit):
  Text.Field{+name, expected} = item
  +target = directory ++ "/" ++ name
  url = "https://raw.githubusercontent.com/bendlang/bend/v" ++ version ++ "/bend2/" ++ name
  do IO<Unit>:
    Host.command("curl", ["-fsSL", "--retry", "2", url, "-o", target])
    contents : String <- Host.read(target)
    digest : String <- Hash.digest(contents, 64n)
    valid(digest, expected, name)

def sources(+directory: String, +version: String) -> IO(Unit):
  do IO<Unit>:
    a : Chan(Unit) <- IO.fork(Unit, fetch(bend(), directory, version))
    b : Chan(Unit) <- IO.fork(Unit, fetch(comp(), directory, version))
    c : Chan(Unit) <- IO.fork(Unit, fetch(main_script(), directory, version))
    d : Chan(Unit) <- IO.fork(Unit, fetch(safe(), directory, version))
    IO.join(Unit, a)
    IO.join(Unit, b)
    IO.join(Unit, c)
    IO.join(Unit, d)

def result(code: U32, temporary: String, destination: String) -> IO(Unit):
  match code:
    case 0:
      do IO<Unit>:
        return Unit{}
    case _:
      do IO<Unit>:
        available : Bool <- Host.is_file(destination ++ "/bend.ts")
        Package.discard(temporary)
        Lex.select(IO(Unit), available, _ => do IO<Unit>: return Unit{},
          _ => IO.die(Unit, code, "Could not install the development checker sources"))

def download(distribution: String, patch: String, version: String, +destination: String) -> IO(Unit):
  do IO<Unit>:
    +temporary : String <- IO.try(String, Host.temporary_directory(distribution ++ "/.checker-"))
    sources(temporary, version)
    Host.command("patch", ["-s", "-d", temporary, "-p1", "-i", patch])
    Host.command("ln", ["-s", "--", "../bend2/base.bend", temporary ++ "/base.bend"])
    Host.command("ln", ["-s", "--", "../bend2/effs", temporary ++ "/effs"])
    code : U32 <- Package.rename(temporary, destination)
    result(code, temporary, destination)

def installed(exists: Bool, distribution: String, patch: String, version: String, +destination: String) -> IO(Unit):
  match exists:
    case True{}: IO.print(destination)
    case False{}:
      do IO<Unit>:
        download(distribution, patch, version, destination)
        IO.print(destination)

def setup(compiler: String, +patch: String, version: String) -> IO(Unit):
  +distribution = Host.parent(Host.parent(compiler))
  do IO<Unit>:
    changes : String <- Host.read(patch)
    revision : String <- Hash.digest(changes ++ "{" ++ String.join(hash_entries([bend(), comp(), main_script(), safe()]), ", ") ++ "}", 64n)
    +destination : String = distribution ++ "/checker-" ++ String.take(revision, 16n)
    exists : Bool <- Host.is_file(destination ++ "/bend.ts")
    installed(exists, distribution, patch, version, destination)
