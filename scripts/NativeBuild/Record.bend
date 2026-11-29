import Base
import ../Tooling/Document.bend as Doc
import ../Tooling/Hash.bend as Hash
import ../Tooling/Paths.bend as Paths
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def record(+output: String) -> String:
  Host.parent(output) ++ "/." ++ Paths.basename(output) ++ ".bwf-native.json"

def success(result: U32 & (String & String)) -> Bool:
  (code, _) = result
  U32.is_eq(code, 0)

def test(flag: String, path: String) -> IO(Bool):
  do IO<Bool>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("test", [flag, path], "", 4096, 10000))
    return success(result)

def matches(parsed: Result<&2, &2, String, Json.Json>, +key: String, +journal: String, file: String) -> IO(String):
  match parsed:
    case Done{+row}:
      +valid = (Bool.not(String.is_empty(key)) && String.eq(key, Doc.text(Doc.get(row, "key")))) ||
        (Bool.not(String.is_empty(journal)) && String.eq(journal, Doc.text(Doc.get(row, "journal"))))
      Lex.select(IO(String), valid, _ =>
        do IO<String>:
          +hash : String <- Hash.file(file)
          return Text.choose(String, String.eq(hash, Doc.text(Doc.get(row, "binary"))), hash, ""), _ => do IO<String>: return "")
    case Fail{_}:
      do IO<String>:
        return ""

def reuse(+output: String, key: String, journal: String) -> IO(String):
  +path = record(output)
  do IO<String>:
    present : Bool <- Host.is_file(path)
    link : Bool <- test("-L", output)
    gpu : Bool <- test("-e", output ++ ".gpu")
    executable : Bool <- Host.executable(output)
    Lex.select(IO(String), present && executable && Bool.not(gpu || link), _ =>
      do IO<String>:
        data : String <- Host.read(path)
        matches(Json.parse(data), key, journal, output), _ => do IO<String>: return "")

def stamp(path: String, binary: String, key: String, +journal: String) -> IO(Unit):
  value = Text.choose(String, String.is_empty(journal), "null", Json.quote(journal))
  Host.write(path, "{\"key\":" ++ Json.quote(key) ++ ",\"binary\":" ++ Json.quote(binary) ++ ",\"journal\":" ++ value ++ "}\n")

def refresh(+output: String, temporary: String, hash: String, key: String, journal: String) -> IO(Unit):
  +path = temporary ++ "/build.json"
  do IO<Unit>:
    stamp(path, hash, key, journal)
    Host.command("mv", ["-f", "--", path, record(output)])

def publish(+output: String, +artifact: String, key: String, journal: String) -> IO(Unit):
  +pending = Host.parent(artifact) ++ "/build.json"
  do IO<Unit>:
    device : Bool <- Host.is_file(artifact ++ ".gpu")
    Lex.select(IO(Unit), device, _ =>
      do IO<Unit>:
        Host.command("mv", ["-f", "--", artifact ++ ".gpu", output ++ ".gpu"])
        Host.command("mv", ["-f", "--", artifact, output]), _ =>
      do IO<Unit>:
        hash : String <- Hash.file(artifact)
        stamp(pending, hash, key, journal)
        Host.command("mv", ["-f", "--", artifact, output])
        Host.command("mv", ["-f", "--", pending, record(output)]))
