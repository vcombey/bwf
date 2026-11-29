import Base
import ./Record.bend as Record
import ./Inputs.bend as Inputs
import ./Files.bend as Files
import ./Toolchain.bend as Toolchain
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def manifest(result: Inputs.Files, +root: String, context: String, journal: Bool) -> IO(String):
  match result:
    case Inputs.External{}:
      do IO<String>:
        return ""
    case Inputs.Cacheable{+names}:
      do IO<String>:
        contents : String <- Hash.checksums(root, names)
        meta : String <- Lex.select(IO(String), journal, _ => Files.identities(Files.absolute_paths(root, names)), _ => do IO<String>: return "")
        Hash.digest(context ++ "\n" ++ meta ++ contents, 64n)

def stage(+root: String, entry: String, key: String) -> IO(String):
  do IO<String>:
    files : Inputs.Files <- Inputs.files(root, [root], [root], False{})
    manifest(files, root, key ++ "\n" ++ Json.quote(String.drop(entry, 1n+String.length(root))), False{})

def pg_settings(items: List<&2, String>) -> List<&2, String>:
  match items:
    case Nil{}: []
    case +value <> rest:
      +tail = pg_settings(rest)
      Text.choose(List<&2, String>, String.starts_with(value, "PG") || String.starts_with(value, "BWF_PG_BIN="),
        Json.quote(value) <> tail, tail)

def journal(+root: String, +entry: String, +bin: String, key: String) -> IO(String):
  +roots = Files.absolute_paths(root, ["examples/canonical", "libs", "src", "scripts"])
  do IO<String>:
    override : String <- Host.environment("BWF_LIBPQ", "")
    Lex.select(IO(String), String.is_empty(override) && String.eq(entry, root ++ "/main.bend"), _ =>
      do IO<String>:
        env : String <- Host.run("env", ["-0"])
        tools : String <- Files.identities(Files.absolute_paths(bin, ["postgres", "initdb", "pg_ctl"]))
        files : Inputs.Files <- Inputs.files(root, roots, entry <> (root ++ "/package-lock.json") <> roots, True{})
        manifest(files, root, key ++ "\n" ++ tools ++ String.join(List.sort(~String, ~String.is_le,
          pg_settings(String.split(env, Chr{0}))), "\n"), True{}), _ => do IO<String>: return "")

def emit(result: IO(String)) -> IO(Unit):
  do IO<Unit>:
    key : String <- result
    IO.print(key)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "reuse" <> file <> key <> journal <> Nil{}: emit(Record.reuse(file, key, journal))
    case _ <> "refresh" <> file <> tmp <> hash <> key <> journal <> Nil{}: Record.refresh(file, tmp, hash, key, journal)
    case _ <> "publish" <> file <> artifact <> key <> journal <> Nil{}: Record.publish(file, artifact, key, journal)
    case _ <> "tools" <> compiler <> Nil{}: emit(Toolchain.key(compiler))
    case _ <> "stage" <> root <> entry <> key <> Nil{}: emit(stage(root, entry, key))
    case _ <> "journal" <> root <> entry <> pg <> key <> Nil{}: emit(journal(root, entry, pg, key))
    case _: IO.die(Unit, 1, "Expected native build inputs")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
