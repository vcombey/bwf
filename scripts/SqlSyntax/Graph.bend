import Base
import ../Tooling/Document.bend as Doc
import ../Tooling/SourceText.bend as SourceText
import ./Module.bend as Module
import ./Parser.bend as P
import ../Stage/Sources.bend as Stage
import ../Dialect/Source.bend as Source
import ../Tooling/Host.bend as Host
import ../Tooling/FrameworkImports.bend as Framework
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def paths(xs: List<String>) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case x <> rest: x <> paths(rest)

def contract(+path: String) -> Bool:
  String.ends_with(path, ".yaml") || String.ends_with(path, ".yml") || String.ends_with(path, ".json")

def supported(+path: String) -> Bool:
  contract(path) || Stage.routes(path) || String.ends_with(path, ".bend") || String.ends_with(path, ".css")

type Imports is Data:
  Imports{paths: List<&2, String>, aliases: List<&2, Sigma<&2, &2, String, _ => Json.Json>>}

def add(imports: Imports, +path: String, +alias: String, present: Bool) -> Imports:
  Imports{+files, +aliases} = imports
  Imports{Text.choose(List<&2, String>, present, path <> files, files), Text.choose(List<&2, Sigma<&2, &2, String, _ => Json.Json>>,
    String.is_empty(alias), aliases, Doc.put(aliases, alias, Json.Str{path}))}

def dependency(+parent: String, +relative: String, +alias: String, +path: String, imports: Imports) -> IO(Imports):
  do IO<Imports>:
    +resolved : String <- Host.canonical_path(Source.import_path(parent, relative))
    +present : Bool <- Host.is_file(resolved)
    +routes : Bool = Stage.routes(resolved)
    Lex.select(IO(Imports), Bool.not(present) && contract(relative),
      _ => IO.die(Imports, 1, path ++ Text.choose(String,String.ends_with(relative,".mf2.json"),": message catalog not found: ",": OpenAPI import not found: ") ++ relative),
      _ => do IO<Imports>: return add(imports, Source.normalize(resolved), alias, present || routes))

def named(+end: Lex.Cursor) -> String:
  +start = Source.scan(Lex.advance(Source.scan(end, Lex.Horizontal{}), 2n), Lex.Horizontal{})
  +name = Source.section(start, Source.scan(start, Lex.Identifier{}))
  Text.choose(String, Source.has_alias(end) && Lex.identifier_start(P.first_char(name)), name, "")

def imported(start: Lex.Cursor, +end: Lex.Cursor, parent: String, path: String, +imports: Imports) -> IO(Imports):
  +relative = Source.section(start, end)
  Lex.select(IO(Imports), supported(relative), _ => dependency(parent, relative, named(end), path, imports), _ => do IO<Imports>: return imports)

def line(+text: String, parent: String, path: String, +imports: Imports) -> IO(Imports):
  +after = Lex.advance(Lex.Cursor{text, 0n}, 6n)
  Lex.select(IO(Imports), String.starts_with(text, "import") && Source.first_is_space(after), _ =>
    +start = Source.scan(after, Lex.Horizontal{})
    imported(start, Source.path_end(start), parent, path, imports), _ => do IO<Imports>: return imports)

def dependencies(lines: List<&2, String>, +parent: String, +path: String, imports: Imports) -> IO(Imports):
  match lines:
    case Nil{}:
      do IO<Imports>:
        return imports
    case first <> rest:
      do IO<Imports>:
        found : Imports <- line(first, parent, path, imports)
        dependencies(rest, parent, path, found)

def scan(queries: P.Queries, +source: String, +path: String) -> IO(Module.Scan):
  match queries:
    case P.Queries{blocks}:
      do IO<Module.Scan>:
        return Module.masked(blocks, source, 0n, [], [])
    case P.Failure{offset, message}: IO.die(Module.Scan, 1, SourceText.at(path, source, offset) ++ ": " ++ message)

def parse(+path: String, +source: String) -> IO(Module.Scan):
  Lex.select(IO(Module.Scan), String.ends_with(path, ".bend") && (String.contains(source, "sql") || String.contains(source, "statement")),
    _ => scan(P.source_scan(source, Lex.Cursor{source, 0n}, []), source, path),
    _ => do IO<Module.Scan>: return Module.Scan{Text.choose(String, contract(path), "", source), []})

type Node is Data:
  Node{file: String, source: String, syntax: String, records: List<&2, Json.Json>, imports: Imports}

def children(node: Node) -> List<&2, String>:
  Node{_, _, _, _, Imports{files, _}} = node
  files

def descriptor(node: Node) -> List<&2, Json.Json>:
  Node{+file, source, syntax, +records, Imports{_, aliases}} = node
  stored = Text.choose(Json.Json, List.is_empty(&2, Json.Json, records) && Bool.not(contract(file)), Json.Null{}, Json.Str{syntax})
  [Json.Str{file}, Json.Str{source}, stored, Json.Arr{records}, Json.Obj{aliases}]

def node(parsed: Module.Scan, +path: String, source: String) -> IO(Node):
  Module.Scan{+syntax, records} = parsed
  do IO<Node>:
    imports : Imports <- dependencies(String.lines(syntax), Host.parent(path), path, Imports{[], []})
    return Node{path, source, syntax, records, imports}

def find_contract(+dir: String, candidates: List<&2, String>) -> IO(String):
  match candidates:
    case Nil{}: IO.die(String, 1, "Route directory " ++ dir ++ "/routes requires openapi.yaml, openapi.yml, or openapi.json in " ++ dir)
    case name <> rest:
      +file = dir ++ "/" ++ name
      do IO<String>:
        found : Bool <- Host.is_file(file)
        Lex.select(IO(String), found, _ => do IO<String>: return file, _ => find_contract(dir, rest))

def read_source(+path: String, +framework: String) -> IO(String):
  Lex.select(IO(String), Stage.routes(path), _ =>
    do IO<String>:
      contract : String <- find_contract(Host.parent(path), ["openapi.yaml", "openapi.yml", "openapi.json"])
      Host.run(framework ++ "/scripts/bend-tool", ["OpenApi", "--routes", framework, contract]),
    _ => SourceText.read(path, "Invalid UTF-8 in " ++ path))

@unsafe
def walk_with(pending: List<&2, String>, +seen: List<&2, String>, +nodes: List<&2, Node>, +framework: String) -> IO(List<&2, Node>):
  match pending:
    case Nil{}:
      do IO<List<&2, Node>>:
        return List.reverse(&2, Node, nodes)
    case +path <> +rest:
      Lex.select(IO(List<&2, Node>), List.contains(~String, ~String.eq, seen, path), _ => walk_with(rest, seen, nodes, framework), _ =>
        do IO<List<&2, Node>>:
          text : String <- read_source(path,framework)
          +raw : String = Framework.source(text,framework,Host.parent(path))
          parsed : Module.Scan <- parse(path, raw)
          +current : Node <- node(parsed, path, raw)
          walk_with(List.append(&2, String, children(current), rest), path <> seen, current <> nodes, framework))

def walk(pending: List<&2, String>, seen: List<&2, String>, nodes: List<&2, Node>) -> IO(List<&2, Node>):
  do IO<List<&2, Node>>:
    framework : String <- Host.environment("BWF_FRAMEWORK_ROOT","")
    walk_with(pending,seen,nodes,framework)
