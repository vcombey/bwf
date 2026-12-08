import Base
import ./Declarations.bend as D
import ./Graph.bend as Graph
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def Fields() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

type Signature is Data:
  Signature{path: String, aliases: Fields, functions: List<&2, D.Function>}

def imports(xs: Fields) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case (_, Json.Str{path}) <> rest: path <> imports(rest)
    case _ <> rest: imports(rest)

def has_html(+path: String, aliases: Fields) -> Bool:
  String.ends_with(path, ".bend") && Bool.not(String.ends_with(path, "/libs/html/Html.bend")) &&
    Doc.exists(Doc.get(Json.Obj{aliases}, "Html"))

def visible(nodes: List<&2, Graph.Node>) -> List<&2, String>:
  match nodes:
    case Nil{}: []
    case Graph.Node{+path, _, _, _, Graph.Imports{_, +aliases}} <> rest:
      +more = visible(rest)
      Lex.select(List<&2, String>, has_html(path, aliases), _ => path <> List.append(&2, String, imports(aliases), more), _ => more)

def declarations(nodes: List<&2, Graph.Node>, +used: List<&2, String>) -> List<&2, Signature>:
  match nodes:
    case Nil{}: []
    case Graph.Node{+path, _, syntax, _, Graph.Imports{_, aliases}} <> tail:
      +rest = declarations(tail, used)
      Lex.select(List<&2, Signature>, List.contains(~String, ~String.eq, used, path),
        _ => Signature{path, aliases, D.functions(Lex.Cursor{syntax, 0n}, [])} <> rest, _ => rest)

def find_module(xs: List<&2, Signature>, +path: String) -> Signature:
  match xs:
    case Nil{}: Signature{path, [], []}
    case +sig <> rest:
      Signature{file, _, _} = sig
      Lex.select(Signature, String.eq(path, file), _ => sig, _ => find_module(rest, path))

def html_type(parts: String & String, file: String, aliases: Fields, +html: String) -> Bool:
  (member, +reversed) = parts
  Bool.not(String.is_empty(html)) && String.eq(String.reverse(member), "Html") &&
    String.eq(Text.choose(String, String.is_empty(reversed), file, Doc.text(Doc.get(Json.Obj{aliases}, String.reverse(reversed)))), html)

def is_html(kind: String, file: String, aliases: Fields, html: String) -> Bool:
  html_type(Text.split_first(String.reverse(kind), '.'), file, aliases, html)

def results(xs: List<&2, D.Function>, +prefix: String, +file: String, +aliases: Fields, +html: String) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case D.Function{_, _, name, kind, _} <> rest:
      +tail = results(rest, prefix, file, aliases, html)
      Text.choose(List<&2, String>, is_html(kind, file, aliases, html), (prefix ++ name) <> tail, tail)

def from_module(module: Signature, prefix: String, html: String) -> List<&2, String>:
  Signature{file, aliases, functions} = module
  results(functions, prefix, file, aliases, html)

def imported(xs: Fields, +modules: List<&2, Signature>, +html: String) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case (alias, Json.Str{file}) <> rest:
      List.append(&2, String, from_module(find_module(modules, file), alias ++ ".", html), imported(rest, modules, html))
    case _ <> rest: imported(rest, modules, html)

def params(xs: List<&2, Text.Field>, +file: String, +aliases: Fields, +html: String) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case Text.Field{name, kind} <> rest:
      Json.Arr{[Json.Str{name}, Json.Boolean{is_html(kind, file, aliases, html)}]} <> params(rest, file, aliases, html)

def scopes(xs: List<&2, D.Function>, +file: String, +aliases: Fields, +html: String) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case D.Function{a, b, _, _, fields} <> rest:
      Json.Arr{[Json.Number{Nat.show(a)}, Json.Number{Nat.show(b)}, Json.Arr{params(fields, file, aliases, html)}]} <> scopes(rest, file, aliases, html)

def components(xs: List<&2, D.Function>, +source: String, acc: Fields) -> Fields:
  match xs:
    case Nil{}: acc
    case D.Function{a, +b, name, _, _} <> rest:
      +next = D.next_line(Lex.Cursor{String.drop(source, b), b})
      stop = Lex.at(D.body_end(next))
      components(rest, source, (name, Json.Arr{[Json.Number{Nat.show(a)}, Json.Number{Nat.show(stop)}]}) <> acc)

def label(s: String) -> Json.Json:
  Json.Str{s}

def metadata(local: Signature, source: String, modules: List<&2, Signature>) -> Json.Json:
  Signature{+file, +aliases, +functions} = local
  +html = Doc.text(Doc.get(Json.Obj{aliases}, "Html"))
  names = List.append(&2, String, results(functions, "", file, aliases, html), imported(aliases, modules, html))
  Json.Obj{[("functions", Json.Arr{Doc.map2(~String, ~Json.Json, ~label, List.sort(~String, ~String.is_le, names))}),
    ("scopes", Json.Arr{scopes(functions, file, aliases, html)}), ("components", Json.Obj{components(functions, source, [])})]}

def line(+node: Graph.Node, +modules: List<&2, Signature>, +views: Bool) -> IO(Unit):
  Graph.Node{+path, _, source, _, Graph.Imports{_, aliases}} = node
  +row = Graph.descriptor(node)
  fields = Lex.select(List<&2, Json.Json>, views, _ =>
    extra = Lex.select(Json.Json, has_html(path, aliases), _ => metadata(find_module(modules, path), source, modules), _ => Json.Null{})
    List.append(&2, Json.Json, row, [extra]), _ => row)
  JsonIO.write(Json.Arr{fields})

def output(nodes: List<&2, Graph.Node>, +modules: List<&2, Signature>, +views: Bool) -> IO(Unit):
  match nodes:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case head <> rest:
      do IO<Unit>:
        line(head, modules, views)
        output(rest, modules, views)

def graph(entries: List<String>, +views: Bool) -> IO(Unit):
  do IO<Unit>:
    +nodes : List<&2, Graph.Node> <- Graph.walk(Graph.paths(entries), [], [])
    modules : List<&2, Signature> = Lex.select(List<&2, Signature>, views, _ => declarations(nodes, visible(nodes)), _ => [])
    output(nodes, modules, views)
