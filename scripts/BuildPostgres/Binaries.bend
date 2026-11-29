import Base
import ../Tooling/Host.bend as Host
import ../../libs/http/Text.bend as Text

def split_version(parts: String & String) -> String:
  (major, _) = parts
  major

def version_major(version: String) -> String:
  last = Text.value_or(List.last(&2, String, String.split(String.trim(version), ' ')), "")
  split_version(Text.split_first(last, '.'))

def missing(+major: String) -> IO(String):
  requirement = Text.choose(String, String.is_empty(major), "", " " ++ major)
  IO.die(String, 1, "PostgreSQL" ++ requirement ++ " server tools not found. Set BWF_PG_BIN to its bin directory.")

def if_found(yes: Bool, use: Unit -> IO(String), skip: Unit -> IO(String)) -> IO(String):
  match yes:
    case True{}: use(Unit{})
    case False{}: skip(Unit{})

def valid_version(found: Bool, directory: String, +major: String) -> IO(Bool):
  match found:
    case False{}:
      do IO<Bool>:
        return False{}
    case True{}:
      do IO<Bool>:
        version : String <- Host.run(directory ++ "/pg_ctl", ["--version"])
        return String.is_empty(major) || String.eq(version_major(version), major)

def validate(+directory: String, major: String, retry: Unit -> IO(String)) -> IO(String):
  do IO<String>:
    postgres : Bool <- Host.executable(directory ++ "/postgres")
    init : Bool <- Host.executable(directory ++ "/initdb")
    controller : Bool <- Host.executable(directory ++ "/pg_ctl")
    valid : Bool <- valid_version(postgres && init && controller, directory, major)
    if_found(valid, _ => Host.canonical_path(directory), retry)

def available(candidates: List<&2, String>, +major: String) -> IO(String):
  match candidates:
    case Nil{}: missing(major)
    case directory <> rest: validate(directory, major, _ => available(rest, major))

def contains_postgres(name: String) -> Bool:
  match name:
    case SNil{}: False{}
    case SCon{+character, +rest}:
      String.starts_with(SCon{character, rest}, "-postgresql-")
        || contains_postgres(rest)

def nix_candidates(names: List<&2, String>) -> List<&2, String>:
  match names:
    case Nil{}: []
    case +name <> rest:
      +candidates = nix_candidates(rest)
      Text.choose(List<&2, String>, contains_postgres(name),
        ("/nix/store/" ++ name ++ "/bin") <> candidates, candidates)

def fallback(+major: String) -> IO(String):
  do IO<String>:
    names : List<&2, String> <- Host.directory_names("/nix/store")
    candidates : List<&2, String> = List.sort(~String, ~String.is_le, nix_candidates(names))
    available(candidates, major)

def search_path(entries: List<&2, String>, +major: String) -> IO(String):
  match entries:
    case Nil{}: fallback(major)
    case +directory <> rest:
      do IO<String>:
        +folder : String = Text.choose(String, String.is_empty(directory), ".", directory)
        present : Bool <- Host.executable(folder ++ "/postgres")
        if_found(present, _ => validate(folder, major, _ => fallback(major)),
          _ => search_path(rest, major))

def expand_home(path: String) -> IO(String):
  match path:
    case SCon{'~', SCon{'/', rest}}:
      do IO<String>:
        home : String <- IO.try(String, IO.get_env("HOME"))
        return home ++ "/" ++ rest
    case _:
      do IO<String>:
        return path

def locate(override: String, +major: String) -> IO(String):
  match override:
    case SNil{}:
      do IO<String>:
        search : String <- Host.environment("PATH", "/bin:/usr/bin")
        search_path(String.split(search, ':'), major)
    case _:
      do IO<String>:
        directory : String <- expand_home(override)
        available([directory], major)

def required_major(+path: String) -> IO(String):
  match path:
    case SNil{}:
      do IO<String>:
        return ""
    case _:
      do IO<String>:
        present : Bool <- Host.is_file(path)
        if_found(present, _ =>
          do IO<String>:
            major : String <- Host.read(path)
            return String.trim(major),
          _ => do IO<String>: return "")

def directory(version_file: String) -> IO(String):
  do IO<String>:
    major : String <- required_major(version_file)
    override : String <- Host.environment("BWF_PG_BIN", "")
    locate(override,major)

def select(version_file: String) -> IO(Unit):
  do IO<Unit>:
    bin : String <- directory(version_file)
    IO.print(bin)
