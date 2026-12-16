import Base
import ../Dialect/Source.bend as Source
import ../HtmlSyntax/Imports.bend as Imports
import ../HtmlSyntax/Project.bend as Html
import ../HtmlSyntax/Render.bend as R
import ../OpenApi/Controller.bend as Controller
import ../Stage/Main.bend as Stage
import ../Stage/Session.bend as Session
import ../Stage/Sources.bend as S
import ../SqlSyntax/Declarations.bend as D
import ../SqlSyntax/Graph.bend as G
import ../SqlSyntax/Module.bend as M
import ../SqlSyntax/Views.bend as Views
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

# An isolated application file may reuse the graph only if all its imports
# (including effect imports) are identical and it still contains no SQL.
def imports(xs: List<&2,String>) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case +line <> rest:
      +tail = imports(rest)
      Lex.select(List<&2,String>,String.contains(line,"import"),_ => line <> tail,_ => tail)

def form_route(+path: String, +source: String) -> Bool:
  (String.ends_with(path,"/get.bend") || String.ends_with(path,"/post.bend")) &&
    (String.contains(source,"View<") || String.contains(source,".Locale") ||
     String.contains(source,"Issue<") || String.contains(source,"Validation(") || String.contains(source,"Result("))

def same_format(before: Bool, after: Bool) -> Bool:
  match before:
    case True{}: after
    case False{}: Bool.not(after)

def compatible(scan: M.Scan, +path: String, +source: String, +old: String) -> Bool:
  match scan:
    case M.Scan{_,Nil{}}:
      # These signatures also determine imports and calls in the generated dispatcher.
      Bool.not(String.ends_with(path, "/layout.bend") || String.ends_with(path, "/not_found.bend") || String.ends_with(path, "/error.bend")) &&
      Bool.not(form_route(path,old) || form_route(path,source)) &&
        same_format(Controller.wants_format(old),Controller.wants_format(source)) &&
        String.eq(String.join(imports(String.lines(source)),"\n"),String.join(imports(String.lines(old)),"\n"))
    case _: False{}

# The full project renderer follows component calls with their enclosing
# form. Never omit those checks when rendering a module in isolation.
def isolated(piece: R.Piece) -> IO(String):
  match piece:
    case R.Piece{body,Nil{}}:
      do IO<String>:
        return body
    case _: IO.die(String,1,"Component requires the full view graph")

def single(modules: List<&2,Html.Module>) -> IO(String):
  match modules:
    case Html.Module{path,nodes,+view,_,_} <> Nil{}:
      do IO<String>:
        piece : R.Piece <- Html.render_result(R.render(nodes,R.Code{0n,String.length(R.source(view))},view,Json.Null{}),path,view)
        isolated(piece)
    case _: IO.die(String,1,"Expected a single view")

def render(+path: String, +source: String, +aliases: Doc.Fields, forms: Json.Json, imported: Json.Json, root: String) -> IO(String):
  +fs = D.functions(Lex.Cursor{source,0n},[])
  +html = Doc.text(Doc.get(Json.Obj{aliases},"Html"))
  local = Views.results(fs,"",path,aliases,html)
  names = List.append(&2,Json.Json,Doc.map2(~String,~Json.Json,~Views.label,local),Doc.items(imported))
  meta : Json.Json = Json.Obj{[("functions",Json.Arr{names}),("scopes",Json.Arr{Views.scopes(fs,path,aliases,html)}),
    ("components",Json.Obj{Views.components(fs,source,[])})]}
  row : Json.Json = Json.Arr{[meta,Json.Obj{aliases},Json.Str{source}]}
  do IO<String>:
    entities : Json.Json <- JF.read(root ++ "/scripts/HtmlSyntax/entities.json")
    modules : List<&2,Html.Module> <- Html.modules(Imports.views([(path,row)],forms),entities)
    single(modules)

def prepare(+input: Json.Json, +path: String, +root: String, +source: String) -> IO(Unit):
  +forms = Doc.get(input,"forms")
  +aliases = Doc.get(input,"aliases")
  +imported = Doc.get(input,"imported")
  modules : Source.Modules = Source.Modules{root ++ "/libs/html/Html.bend",root ++ "/libs/sql/Sql.bend",root ++ "/libs/http/Transport.bend"}
  do IO<Unit>:
    body : String <- Lex.select(IO(String),Doc.exists(imported),_ =>
      render(path,source,Imports.fields(aliases),forms,imported,root),_ => do IO<String>: return source)
    code : String <- Stage.bend_urls(root,path,body,aliases,forms,False{})
    prefix : String = Doc.text(Doc.get(input,"sessionPrefix"))
    adapted : String <- Source.adapted(path,Session.specialize(String.join(S.lines(String.lines(code)),"\n"),prefix),modules)
    Host.write(Doc.text(Doc.get(input,"output")),adapted)

def refresh(file: String) -> IO(Unit):
  do IO<Unit>:
    +input : Json.Json <- JF.read(file)
    +path : String = Doc.text(Doc.get(input,"path"))
    +root : String = Doc.text(Doc.get(input,"root"))
    +source : String <- G.read_source(path,root)
    parsed : M.Scan <- G.parse(path,source)
    Lex.select(IO(Unit),compatible(parsed,path,source,Doc.text(Doc.get(input,"old"))),
      _ => prepare(input,path,root,source),_ => do IO<Unit>: return Unit{})

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> input <> Nil{}: refresh(input)
    case _: IO.die(Unit,1,"Expected one development module")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
