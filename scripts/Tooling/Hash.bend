import Base
import ./Host.bend as Host

def argv(parts: List<&2, String>) -> List<String>:
  match parts:
    case Nil{}: []
    case item <> rest: item <> argv(rest)

def checksums(root: String, paths: List<&2, String>) -> IO(String):
  script : String = "cd \"$1\" || exit; shift; if command -v sha256sum >/dev/null 2>&1; then exec sha256sum -- \"$@\"; else exec shasum -a 256 -- \"$@\"; fi"
  Host.run("sh", "-c" <> script <> "bwf-checksums" <> root <> argv(paths))

def filter() -> String:
  "if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi"

def file(path: String) -> IO(String):
  do IO<String>:
    result : String <- Host.run("sh", ["-c", "exec < \"$1\" || exit; " ++ filter(), "bwf-file-digest", path])
    return String.take(result, 64n)

def digest(text: String, length: Nat) -> IO(String):
  do IO<String>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String),
      Process.run("sh", ["-c", filter()], text, 4096, 10000))
    checksum : String <- Host.process_result(result)
    return String.take(checksum, length)
