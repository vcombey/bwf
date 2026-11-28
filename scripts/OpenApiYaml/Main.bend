import Base
import ./Document.bend as Document
import ./Events.bend as Events
import ./Merge.bend as Merge
import ./Scalars.bend as Scalar
import ../Tooling/Host.bend as Host
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

type Frame is Data:
  Frame{kind: U32, line: U32, tag: String, anchor: String, values: List<&2, Json.Json>}

type Anchor is Data:
  Anchor{name: String, value: Json.Json}

def at_line(message: String, line: U32) -> String:
  message ++ " at line " ++ U32.show(line)

def reference(anchors: List<&2, Anchor>, +name: String) -> Maybe<&2, Json.Json>:
  match anchors:
    case Nil{}: None{}
    case Anchor{key, value} <> rest:
      Lex.select(Maybe<&2, Json.Json>, String.eq(key, name), _ => Some{value}, _ => reference(rest, name))

def parent_anchor(frames: List<&2, Frame>, +name: String) -> Bool:
  match frames:
    case Nil{}: False{}
    case Frame{_, _, _, anchor, _} <> rest: String.eq(anchor, name) || parent_anchor(rest, name)

def anchored(value: Maybe<&2, Json.Json>) -> Bool:
  match value:
    case Some{_}: True{}
    case None{}: False{}

def save(+name: String, document: Json.Json, anchors: List<&2, Anchor>) -> List<&2, Anchor>:
  match name:
    case SNil{}: anchors
    case _: Anchor{name, document} <> anchors

def duplicate_anchor(+name: String, anchors: List<&2, Anchor>, frames: List<&2, Frame>) -> Bool:
  Bool.not(String.is_empty(name)) && (anchored(reference(anchors, name)) || parent_anchor(frames, name))

def add(value: Json.Json, frames: List<&2, Frame>) -> List<&2, Frame>:
  match frames:
    case Frame{kind, line, tag, anchor, contents} <> rest: Frame{kind, line, tag, anchor, value <> contents} <> rest
    case _: []

def pairs(items: List<&2, Json.Json>) -> List<&2, Json.Json>:
  match items:
    case key <> value <> rest: Json.Arr{[key, value]} <> pairs(rest)
    case _: []

def structure(name: String, values: List<&2, Json.Json>, line: U32) -> Json.Json:
  Json.Obj{[(name, Json.Arr{[Json.Number{U32.show(line)}, Json.Arr{values}]})]}

def mapping(name: String, values: List<&2, Json.Json>, +line: U32) -> Result<&2, &2, String, Json.Json>:
  do Result<&2, &2, String, Json.Json>:
    flattened : List<&2, Json.Json> <- Merge.flatten(pairs(values), line, [], [])
    return structure(name, flattened, line)

def mapping_fields(+tag: String, +values: List<&2, Json.Json>, +line: U32) -> Result<&2, &2, String, Json.Json>:
  Lex.select(Result<&2, &2, String, Json.Json>, String.is_empty(tag) || String.eq(tag, "!") ||
    String.eq(tag, "tag:yaml.org,2002:map"), _ => mapping("map", values, line),
      _ => Lex.select(Result<&2, &2, String, Json.Json>, String.eq(tag, "tag:yaml.org,2002:set"),
        _ => mapping("set", values, line), _ => Fail{at_line("Unsupported OpenAPI YAML tag " ++ tag, line)}))

def sequence_fields(+tag: String, +values: List<&2, Json.Json>, +line: U32) -> Result<&2, &2, String, Json.Json>:
  Lex.select(Result<&2, &2, String, Json.Json>, String.is_empty(tag) || String.eq(tag, "!") ||
    String.eq(tag, "tag:yaml.org,2002:seq"), _ => Done{Json.Arr{values}},
      _ => Lex.select(Result<&2, &2, String, Json.Json>,
        String.eq(tag, "tag:yaml.org,2002:omap") || String.eq(tag, "tag:yaml.org,2002:pairs"),
        _ => Done{structure("pairs", values, line)}, _ => Fail{at_line("Unsupported OpenAPI YAML tag " ++ tag, line)}))

def complete(kind: U32, tag: String, values: List<&2, Json.Json>, line: U32) -> Result<&2, &2, String, Json.Json>:
  match kind:
    case 7: sequence_fields(tag, List.reverse(&2, Json.Json, values), line)
    case 9: mapping_fields(tag, List.reverse(&2, Json.Json, values), line)
    case _: Fail{at_line("Unexpected YAML block ending", line)}

def root(stack: List<&2, Frame>) -> Result<&2, &2, String, Json.Json>:
  match stack:
    case Frame{0, _, _, _, Nil{}} <> Nil{}: Done{Json.Null{}}
    case Frame{0, _, _, _, [root]} <> Nil{}: Done{root}
    case _: Fail{"Expected one OpenAPI YAML document"}

def value(parsed: Result<&2, &2, String, Json.Json>, resume: Json.Json -> Result<&2, &2, String, Json.Json>)
           -> Result<&2, &2, String, Json.Json>:
  match parsed:
    case Done{document}: resume(document)
    case Fail{error}: Fail{error}

def alias(found: Maybe<&2, Json.Json>, line: U32) -> Result<&2, &2, String, Json.Json>:
  match found:
    case Some{item}: Done{item}
    case None{}: Fail{at_line("Unknown or recursive YAML alias", line)}

def add_node(+document: Json.Json, frames: List<&2, Frame>, anchor: String, anchors: List<&2, Anchor>,
            resume: List<&2, Frame> -> List<&2, Anchor> -> Result<&2, &2, String, Json.Json>)
            -> Result<&2, &2, String, Json.Json>:
  resume(add(document, frames), save(anchor, document, anchors))

def closed(start: List<&2, Frame>, resume: List<&2, Frame> -> String -> Json.Json -> Result<&2, &2, String, Json.Json>)
           -> Result<&2, &2, String, Json.Json>:
  match start:
    case Frame{kind, line, tag, anchor, values} <> remaining:
      value(complete(kind, tag, values, line), item => resume(remaining, anchor, item))
    case _: Fail{"Unexpected YAML block ending"}

def open(+line: U32, +anchor: String, +frames: List<&2, Frame>, +anchors: List<&2, Anchor>,
         proceed: Unit -> Result<&2, &2, String, Json.Json>) -> Result<&2, &2, String, Json.Json>:
  Lex.select(Result<&2, &2, String, Json.Json>, duplicate_anchor(anchor, anchors, frames),
    _ => Fail{at_line("Duplicate YAML anchor " ++ anchor, line)}, proceed)

@unsafe
def parse(events: List<&2, Events.YamlEvent>, +frames: List<&2, Frame>, +anchors: List<&2, Anchor>, +documents: U32)
          -> Result<&2, &2, String, Json.Json>:
  match events:
    case Nil{}: root(frames)
    case Events.YamlEvent{3, line, _, _, _, _} <> rest:
      Lex.select(Result<&2, &2, String, Json.Json>, U32.is_eq(documents, 0),
        _ => parse(rest, frames, anchors, 1), _ => Fail{at_line("Expected one OpenAPI YAML document", line)})
    case Events.YamlEvent{4, _, _, _, _, _} <> rest: parse(rest, frames, anchors, documents)
    case Events.YamlEvent{5, line, _, name, _, _} <> rest:
      value(alias(reference(anchors, name), line), item => parse(rest, add(item, frames), anchors, documents))
    case Events.YamlEvent{6, +line, tag, +anchor, token, style} <> rest:
      open(line, anchor, frames, anchors, _ => value(Scalar.tagged(tag, token, U32.is_eq(style, 1)),
        item => add_node(item, frames, anchor, anchors, stack => names => parse(rest, stack, names, documents))))
    case Events.YamlEvent{8, _, _, _, _, _} <> rest:
      closed(frames, stack => anchor => item =>
        add_node(item, stack, anchor, anchors, next => names => parse(rest, next, names, documents)))
    case Events.YamlEvent{10, _, _, _, _, _} <> rest:
      closed(frames, stack => anchor => item =>
        add_node(item, stack, anchor, anchors, next => names => parse(rest, next, names, documents)))
    case Events.YamlEvent{+kind, +line, tag, +anchor, _, _} <> rest:
      open(line, anchor, frames, anchors, _ => parse(rest, Frame{kind, line, tag, anchor, []} <> frames, anchors, documents))

def finish(document: Result<&2, &2, String, Json.Json>) -> IO(Unit):
  match document:
    case Fail{message}: IO.die(Unit, 1, message)
    case Done{value}: JsonIO.stream([Json.Value{value}])

def convert(path: String, canonical: Bool) -> IO(Unit):
  do IO<Unit>:
    source : String <- Host.read(path)
    events : List<&2, Events.YamlEvent> <- IO.try(List<&2, Events.YamlEvent>, Events.read(source))
    +tree : Result<&2, &2, String, Json.Json> = parse(List.reverse(&2, Events.YamlEvent, events), [Frame{0, 1, "", "", []}], [], 0)
    finish(Lex.select(Document.Value, canonical, _ => Result.bind(&2, &2, String, Json.Json, Json.Json, tree, Document.document), _ => tree))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> file <> Nil{}: convert(file, False{})
    case _ <> "--json" <> file <> Nil{}: convert(file, True{})
    case _: IO.die(Unit, 1, "Expected an OpenAPI file")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
