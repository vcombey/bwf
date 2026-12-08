import Base
import ../OpenApiGraph/Methods.bend as Methods
import ../OpenApiCode/SchemaGraph.bend as Graph
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Names.bend as Names
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Action is Data:
  Action{id: String, name: String, verb: String, route: String, file: String, mcp: Bool}

def plain_char(+c: Char) -> Bool:
  Char.is_alpha(c) || Char.is_digit(c) || Char.is_eq(c, '_') || Char.is_eq(c, '-')

def plain_tail(text: String) -> Bool:
  match text:
    case SNil{}: True{}
    case SCon{c, rest}: plain_char(c) && plain_tail(rest)

def plain_segment(text: String) -> Bool:
  match text:
    case SCon{+c, rest}: (Char.is_alpha(c) || Char.is_eq(c, '_')) && plain_tail(rest)
    case SNil{}: False{}

def segment_name(+seg: String) -> Result<&2, &2, String, String>:
  Lex.select(Result<&2, &2, String, String>, String.starts_with(seg, "{") && String.ends_with(seg, "}"), _ =>
    +param = String.take(String.drop(seg, 1n), Nat.sub(String.length(seg), 2n))
    +folder = "_" ++ param
    Lex.select(Result<&2, &2, String, String>, Bool.not(String.is_empty(param)) && plain_segment(folder),
      _ => Done{folder}, _ => Fail{"Invalid path parameter segment " ++ seg ++ " for routes/"}), _ =>
    Lex.select(Result<&2, &2, String, String>, plain_segment(seg),
      _ => Done{seg}, _ => Fail{"Invalid path segment " ++ seg ++ " for routes/ (segments must start with a letter or _ and use letters, digits, _ or -)"}))

def route_segments(parts: List<&2, String>) -> Result<&2, &2, String, List<&2, String>>:
  match parts:
    case Nil{}: Done{[]}
    case SNil{} <> rest: route_segments(rest)
    case seg <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        head : String <- segment_name(seg)
        tail : List<&2, String> <- route_segments(rest)
        return head <> tail

def route_file(+raw_path: String, +verb: String) -> Result<&2, &2, String, String>:
  +method = String.to_lower(verb)
  do Result<&2, &2, String, String>:
    +segs : List<&2, String> <- route_segments(String.split(raw_path, '/'))
    return Text.choose(String, List.is_empty(&2, String, segs),
      "routes/" ++ method ++ ".bend",
      "routes/" ++ String.join(segs, "/") ++ "/" ++ method ++ ".bend")

def action(+raw_path: String, +verb: String, +spec: Json.Json) -> Result<&2, &2, String, Action>:
  +id = Doc.text(Doc.get(spec, "operationId"))
  +name = Names.first_upper(Names.identifier(id))
  Lex.select(Result<&2, &2, String, Action>, String.is_empty(id), _ => Fail{"Expected a nonempty operationId"}, _ =>
    do Result<&2, &2, String, Action>:
      file : String <- route_file(raw_path, verb)
      return Action{id, name, verb, raw_path, file, Doc.truth(Doc.get(spec, "x-bwf-mcp"))})

def operations(+raw_path: String, items: Doc.Fields) -> Result<&2, &2, String, List<&2, Action>>:
  match items:
    case Nil{}: Done{[]}
    case (verb, spec) <> rest:
      do Result<&2, &2, String, List<&2, Action>>:
        item : Action <- action(raw_path, verb, spec)
        tail : List<&2, Action> <- operations(raw_path, rest)
        return item <> tail

def path_item(node: Graph.Node) -> Doc.Fields:
  Graph.Node{_, item, _} = node
  Graph.object(item)

def actions(items: Doc.Fields, +doc: Json.Json, +legacy: Bool, +oas32: Bool) -> Result<&2, &2, String, List<&2, Action>>:
  match items:
    case Nil{}: Done{[]}
    case (raw_path, raw) <> rest:
      do Result<&2, &2, String, List<&2, Action>>:
        node : Graph.Node <- Graph.resolve(raw, doc, legacy, [], Json.Null{})
        here : Doc.Fields <- Methods.operations(path_item(node), oas32)
        head : List<&2, Action> <- operations(raw_path, here)
        tail : List<&2, Action> <- actions(rest, doc, legacy, oas32)
        return List.append(&2, Action, head, tail)

def check_unique(items: List<&2, Action>, +seen: List<&2, String>) -> Result<&2, &2, String, Unit>:
  match items:
    case Nil{}: Done{Unit{}}
    case Action{_, _, _, _, +file, _} <> rest:
      Lex.select(Result<&2, &2, String, Unit>, List.contains(~String, ~String.eq, seen, file),
        _ => Fail{"Multiple OpenAPI operations map to the same route file " ++ file},
        _ => check_unique(rest, file <> seen))

def verb_file(name: String) -> Bool:
  List.contains(~String, ~String.eq,
    ["get.bend", "post.bend", "put.bend", "patch.bend", "delete.bend", "query.bend", "head.bend", "options.bend", "trace.bend"],
    name)

@unsafe
def walk_entries(entries: List<&2, String>, +dir: String, +rel: String) -> IO(List<&2, String>):
  match entries:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case +entry <> rest:
      +full = dir ++ "/" ++ entry
      +sub = rel ++ "/" ++ entry
      do IO<List<&2, String>>:
        is_f : Bool <- Host.is_file(full)
        head : List<&2, String> <- Lex.select(IO(List<&2, String>), is_f, _ =>
          do IO<List<&2, String>>:
            return Text.choose(List<&2, String>, verb_file(entry), [sub], []), _ =>
          walk_dir(full, sub))
        tail : List<&2, String> <- walk_entries(rest, dir, rel)
        return List.append(&2, String, head, tail)

@unsafe
def walk_dir(+dir: String, +rel: String) -> IO(List<&2, String>):
  do IO<List<&2, String>>:
    entries : List<&2, String> <- Host.directory_names(dir)
    walk_entries(List.sort(~String, ~String.is_le, entries), dir, rel)

def expected_files(items: List<&2, Action>) -> List<&2, String>:
  match items:
    case Nil{}: []
    case Action{_, _, _, _, file, _} <> rest: file <> expected_files(rest)

def check_orphans(found: List<&2, String>, +expected: List<&2, String>, +contract: String) -> IO(Unit):
  match found:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case +file <> rest:
      Lex.select(IO(Unit), List.contains(~String, ~String.eq, expected, file),
        _ => check_orphans(rest, expected, contract),
        _ => IO.die(Unit, 1, "Unexpected route file " ++ file ++ " (not declared in " ++ contract ++ ")"))

def controller_imports(items: List<&2, Action>, +dir: String) -> IO(String):
  match items:
    case Nil{}:
      do IO<String>:
        return ""
    case Action{id, +name, verb, route, +path, _} <> rest:
      do IO<String>:
        found : Bool <- Host.is_file(dir ++ "/" ++ path)
        Lex.select(IO(String), found, _ =>
          do IO<String>:
            tail : String <- controller_imports(rest, dir)
            return "import ./" ++ path ++ " as Action" ++ name ++ "\n" ++ tail,
          _ => IO.die(String, 1, "Operation " ++ id ++ " (" ++ verb ++ " " ++ route ++ "): route file not found at " ++ path))

def handler_cases(items: List<&2, Action>) -> List<&2, String>:
  match items:
    case Nil{}: []
    case Action{_, +name, _, _, _, _} <> rest:
      ("    case Api.On" ++ name ++ "{}: Action" ++ name ++ ".action") <> handler_cases(rest)

def exposed(item: Action) -> Bool:
  Action{_, _, _, _, _, mcp} = item
  mcp

def endpoints(items: List<&2, Action>) -> String:
  match items:
    case Nil{}: "def endpoints() -> List<&1, Router.Endpoint>:\n  []\n"
    case +routes:
      "def handler(op: Api.Operation) -> Api.Handler(op):\n  match op:\n" ++
      String.join(handler_cases(routes), "\n") ++ "\n\n" ++
      "def endpoints() -> List<&1, Router.Endpoint>:\n  " ++
      Lex.select(String, List.any(~&2, ~Action, ~exposed, routes), _ => "Api.mount_mcp(~handler) <> ", _ => "") ++
      "Api.mount(~handler)\n"

def describe(+doc: Json.Json) -> Result<&2, &2, String, List<&2, Action>>:
  +version = Doc.text(Doc.get(doc, "openapi"))
  do Result<&2, &2, String, List<&2, Action>>:
    +items : List<&2, Action> <- actions(Graph.object(Doc.get(doc, "paths")), doc,
      String.starts_with(version, "3.0."), String.starts_with(version, "3.2."))
    _ : Unit <- check_unique(items, [])
    return items

def source(+path: String, result: Result<&2, &2, String, List<&2, Action>>) -> IO(String):
  match result:
    case Fail{error}: IO.die(String, 1, path ++ ": " ++ error)
    case Done{+items}:
      +dir = Host.parent(path)
      +contract = Paths.basename(path)
      do IO<String>:
        imports : String <- controller_imports(items, dir)
        found : List<&2, String> <- walk_dir(dir ++ "/routes", "routes")
        check_orphans(found, expected_files(items), contract)
        return "import Base\nimport Bwf.Router as Router\n" ++
          "import ./" ++ contract ++ " as Api\n" ++ imports ++ "\n" ++ endpoints(items)
