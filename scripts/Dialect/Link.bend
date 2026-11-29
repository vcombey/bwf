import Base
import ./Source.bend as Source
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def replacement(built: Maybe<&2, String>, head: String, tail: String, original: String) -> String:
  match built:
    case Some{address}: head ++ address ++ tail
    case None{}: original

def rewrite_import(+line: String, +directory: String, +targets: List<&2, Text.Field>,
                   +start: Lex.Cursor, +end: Lex.Cursor) -> String:
  +path = Source.section(start, end)
  +accepted = String.ends_with(path, ".bend")
  Lex.select(String, accepted,
    _ => replacement(Text.lookup(targets, Source.normalize(Source.import_path(directory, path))),
      String.take(line, Lex.at(start)), Lex.text(end), line), _ => line)

def redirect(+line: String, +directory: String, +targets: List<&2, Text.Field>, +after: Lex.Cursor) -> String:
  Lex.select(String, String.starts_with(line, "import") && Source.first_is_space(after),
    _ =>
      +path = Source.scan(after, Lex.Horizontal{})
      rewrite_import(line, directory, targets, path, Source.path_end(path)), _ => line)

def lines(parts: List<&2, String>, +directory: String, +targets: List<&2, Text.Field>) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case +line <> rest:
      redirect(line, directory, targets, Lex.advance(Lex.Cursor{line, 0n}, 6n)) <> lines(rest, directory, targets)

def write(changed: Bool, path: String, contents: String) -> IO(Unit):
  match changed:
    case True{}: Host.write(path, contents)
    case False{}:
      do IO<Unit>:
        return Unit{}

def rewrite(+path: String, targets: List<&2, Text.Field>) -> IO(Unit):
  do IO<Unit>:
    +before : String <- Host.read(path)
    +after : String = String.join(lines(String.lines(before), Host.parent(path), targets), "\n")
    write(Bool.not(String.eq(before, after)), path, after)

def files(entries: List<&2, String>, +targets: List<&2, Text.Field>) -> IO(Unit):
  match entries:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case SNil{} <> rest: files(rest, targets)
    case path <> rest:
      do IO<Unit>:
        rewrite(path, targets)
        files(rest, targets)

def paths(entries: List<&2, Sigma<&2, &2, String, _ => Json.Json>>) -> List<&2, Text.Field>:
  match entries:
    case Nil{}: []
    case (path, Json.Str{address}) <> rest: Text.Field{path, address} <> paths(rest)
    case _ <> rest: paths(rest)

def handle(document: Result<&2, &2, String, Json.Json>, stage: String) -> IO(Unit):
  match document:
    case Done{Json.Obj{targets}}:
      do IO<Unit>:
        files_list : String <- Host.run("find", [stage, "-type", "f", "-name", "*.bend", "-print0"])
        files(String.split(files_list, Chr{0}), paths(targets))
    case _: IO.die(Unit, 1, "Expected staged Bend import mappings")

def imports(stage: String, input: String) -> IO(Unit):
  do IO<Unit>:
    contents : String <- Host.read(input)
    handle(Json.parse(contents), stage)
