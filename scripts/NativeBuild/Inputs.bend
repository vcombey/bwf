import Base
import ../Dialect/Source.bend as Source
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def inside(roots: List<&2, String>, +path: String) -> Bool:
  match roots:
    case Nil{}: False{}
    case +root <> rest: String.eq(path, root) || String.starts_with(path, root ++ "/") || inside(rest, path)

def extension(path: String, endings: List<&2, String>) -> Bool:
  match endings:
    case Nil{}: False{}
    case suffix <> rest:
      +name = path
      String.ends_with(name, suffix) || extension(name, rest)

def journal_input(+path: String) -> Bool:
  String.starts_with(path, "scripts/I18n/") ||
    extension(path, [".bend", ".css", ".yaml", ".yml", ".json", ".sql", ".h", ".c", ".js", ".ts", ".patch"]) ||
    List.contains(~String, ~String.eq, ["scripts/bwf", "scripts/bwf-compile", "scripts/dev-cc", "scripts/bend-tool", "scripts/bwf-migrate", "scripts/install-bend"], path)

def relative_import(roots: List<&2, String>, directory: String, +name: String, journal: Bool) -> IO(Bool):
  Lex.select(IO(Bool), String.eq(name, "Base") || String.eq(name, "Bwf.Db"), _ => do IO<Bool>: return True{}, _ =>
    Lex.select(IO(Bool), (String.starts_with(name, "./") || String.starts_with(name, "../")) &&
      Bool.not(journal && String.ends_with(name, ".css")), _ =>
      do IO<Bool>:
        +resolved : String <- Host.canonical_path(directory ++ "/" ++ name)
        +present : Bool <- Host.is_file(resolved)
        route_dir : Bool <- Lex.select(IO(Bool), Bool.not(present) && (String.eq(name, "./routes") || String.ends_with(name, "/routes")),
          _ =>
            do IO<Bool>:
              names : List<&2, String> <- Host.directory_names(resolved)
              return Bool.not(List.is_empty(&2, String, names)),
          _ => do IO<Bool>: return False{})
        return (present || route_dir) && inside(roots, Source.normalize(resolved)), _ => do IO<Bool>: return False{}))

def strip_quotes(text: String) -> String:
  match text:
    case SCon{'"', tail}: strip_quotes(tail)
    case _: text

def imports(lines: List<&2, String>, +roots: List<&2, String>, +dir: String, +journal: Bool) -> IO(Bool):
  match lines:
    case Nil{}:
      do IO<Bool>:
        return True{}
    case raw <> +rest:
      +text = String.trim_start(raw)
      +after = Lex.advance(Lex.Cursor{text, 0n}, 6n)
      Lex.select(IO(Bool), String.starts_with(text, "import") && Source.first_is_space(after), _ =>
        do IO<Bool>:
          +start : Lex.Cursor = Source.scan(after, Lex.Horizontal{})
          name : String = String.reverse(strip_quotes(String.reverse(strip_quotes(Source.section(start, Source.path_end(start))))))
          safe : Bool <- relative_import(roots, dir, name, journal)
          Lex.select(IO(Bool), safe, _ => imports(rest, roots, dir, journal), _ => do IO<Bool>: return False{}),
        _ => imports(rest, roots, dir, journal))

def header_target(path: String) -> Bool:
  match path:
    case SCon{'<', +rest}: String.starts_with(rest, "/") || String.starts_with(rest, "..")
    case SCon{+c, _}: Char.is_alpha(c) || Char.is_eq(c, '_') || Char.is_eq(c, '"')
    case SNil{}: False{}

def directive(+line: String, +name: String) -> Bool:
  String.starts_with(line, name) && header_target(String.trim_start(String.drop(line, String.length(name))))

def header(line: String) -> Bool:
  match line:
    case SCon{'#', rest}:
      +text = String.trim_start(rest)
      directive(text, "include") || directive(text, "embed") || directive(text, "import")
    case _: False{}

def local_header(lines: List<&2, String>) -> Bool:
  match lines:
    case Nil{}: False{}
    case line <> tail: header(String.trim_start(line)) || local_header(tail)

def safe(+file: String, roots: List<&2, String>, +journal: Bool) -> IO(Bool):
  Lex.select(IO(Bool), extension(file, [".bend"]), _ =>
    do IO<Bool>:
      source : String <- Host.read(file)
      imports(String.lines(source), roots, Host.parent(file), journal), _ =>
    Lex.select(IO(Bool), Bool.not(journal) && extension(file, [".c", ".h"]), _ =>
      do IO<Bool>:
        source : String <- Host.read(file)
        return Bool.not(local_header(String.lines(source))), _ => do IO<Bool>: return True{}))

type Files is Data:
  Cacheable{names: List<&2, String>}
  External{}

def append_path(result: Files, name: String) -> Files:
  match result:
    case External{}: External{}
    case Cacheable{items}: Cacheable{name <> items}

def collect(pathnames: List<&2, String>, +base: String, +roots: List<&2, String>, +journal: Bool) -> IO(Files):
  match pathnames:
    case Nil{}:
      do IO<Files>:
        return Cacheable{[]}
    case +path <> +rest:
      +name = String.drop(path, Nat.add(String.length(base), 1n))
      Lex.select(IO(Files), String.is_empty(path) || (journal && Bool.not(journal_input(name))), _ => collect(rest, base, roots, journal), _ =>
        do IO<Files>:
          present : Bool <- Host.is_file(path)
          Lex.select(IO(Files), present, _ =>
            do IO<Files>:
              ok : Bool <- safe(path, roots, journal)
              Lex.select(IO(Files), ok, _ =>
                do IO<Files>:
                  tail : Files <- collect(rest, base, roots, journal)
                  return append_path(tail, name), _ => do IO<Files>: return External{}),
            _ => collect(rest, base, roots, journal)))

def existing(paths: List<&2, String>) -> IO(List<&2, String>):
  match paths:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case +path <> rest:
      do IO<List<&2, String>>:
        +file : Bool <- Host.is_file(path)
        names : List<&2, String> <- Lex.select(IO(List<&2, String>), file, _ => do IO<List<&2, String>>: return [], _ => Host.directory_names(path))
        +tail : List<&2, String> <- existing(rest)
        return Text.choose(List<&2, String>, file || Bool.not(List.is_empty(&2, String, names)), path <> tail, tail)

def files(+base: String, +roots: List<&2, String>, search: List<&2, String>, journal: Bool) -> IO(Files):
  do IO<Files>:
    roots_to_read : List<&2, String> <- existing(search)
    args : List<String> = Hash.argv(List.append(&2, String, roots_to_read, ["(", "-type", "f", "-o", "-type", "l", ")", "-print0"]))
    result : String <- Host.run("find", "-H" <> args)
    collect(List.sort(~String, ~String.is_le, String.split(result, Chr{0})), base, roots, journal)
