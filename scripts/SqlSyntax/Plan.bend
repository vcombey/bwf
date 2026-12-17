import Base
import ./Graph.bend as G
import ../Tooling/JsonFile.bend as JF
import ./Views.bend as Views
import ../Stage/Sources.bend as S
import ../OpenApi/Imports.bend as ApiImports
import ../OpenApi/Controller.bend as Controller
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Project.bend as Project
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Uses is Data:
  Uses{db: Bool, api: Bool, generated: Bool}

def uses(xs: List<&2,G.Node>, db: Bool, api: Bool, generated: Bool) -> Uses:
  match xs:
    case Nil{}: Uses{db,api,generated}
    case G.Node{+path,_,+masked,records,G.Imports{_,aliases}} <> rest:
      uses(rest, db || String.ends_with(path,"/Gen/Db.bend") || Bool.not(List.is_empty(&2,Json.Json,records)), api || S.contract(path),
        generated || S.module_path(path) || S.generated(path) || Views.has_html(path,aliases))

def names(xs: List<&2,G.Node>) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case G.Node{path,_,_,_,_} <> rest: path <> names(rest)

def common(a: List<&2,String>, b: List<&2,String>) -> List<&2,String>:
  match a b:
    case +x <> xs y <> ys: Lex.select(List<&2,String>,String.eq(x,y),_ => x <> common(xs,ys),_ => [])
    case _ _: []

def ancestor(xs: List<&2,String>, parts: List<&2,String>) -> String:
  match xs:
    case Nil{}: "/" ++ String.join(parts,"/")
    case x <> rest: ancestor(rest,common(parts,Paths.parts(Host.parent(x))))

# Include only the dispatch decision in the dev cache key. Editing the SQL
# or markup of an action should not invalidate the generated API.
def formats(xs: List<&2,G.Node>) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case G.Node{+path,source,_,_,_} <> rest:
      +tail = formats(rest)
      Lex.select(Doc.Fields,String.contains(path,"/routes/") && String.ends_with(path,".bend"),
        _ => (path,Json.Boolean{Controller.wants_format(source)}) <> tail,_ => tail)

def contracts(xs: List<&2,G.Node>, +libs: Doc.Fields, +choices: Json.Json) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case G.Node{+path,source,_,_,_} <> rest:
      +tail = contracts(rest,libs,choices)
      Lex.select(Doc.Fields,S.contract(path),_ => (path,Json.Arr{[Json.Str{source},Json.Obj{libs},choices]}) <> tail,_ => tail)

def views(xs: List<&2,G.Node>, +signatures: List<&2,Views.Signature>) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case G.Node{+path,+source,syntax,_,G.Imports{_,+aliases}} <> rest:
      +tail = views(rest,signatures)
      Lex.select(Doc.Fields,Views.has_html(path,aliases),_ =>
        (path,Json.Arr{[Views.metadata(Views.find_module(signatures,path),syntax,signatures),Json.Obj{aliases},Json.Str{source}]}) <> tail,_ => tail)

def row(node: G.Node) -> Json.Json:
  Json.Arr{G.descriptor(node)}

def plan(+root: String, +entry: String, +dir: String, +scratch: String, +modern: Bool, +store: String, +original: List<&2,G.Node>, features: Uses) -> IO(Unit):
  Uses{+db,+api,+generated} = features
  +libs = ApiImports.libraries()
  Lex.select(IO(Unit),Bool.not(db || generated || modern) && String.is_empty(store), _ => IO.print(Json.quote(entry)), _ =>
    do IO<Unit>:
      +all : List<&2,G.Node> = original
      +base : String = ancestor(names(all),Paths.parts(Host.parent(entry)))
      +modules : List<&2,Views.Signature> = Views.declarations(original,Views.visible(original))
      JF.write(scratch ++ "/plan",Json.Obj{[("project",Json.Str{root}),("stage",Json.Str{dir}),("base",Json.Str{base}),("entry",Json.Str{entry}),
        ("files",Json.Arr{Doc.map2(~G.Node,~Json.Json,~row,all)}),("modern",Json.Boolean{modern}),("store",Json.Str{store})]})
      JF.write(scratch ++ "/views",Json.Obj{views(original,modules)})
      JF.write(scratch ++ "/contracts",Json.Obj{contracts(original,libs,Json.Obj{formats(original)})})
      IO.print(Result.default(&2,&2,String,String,Json.render(Json.Arr{[Json.Str{S.output(S.staged(dir,base,entry))},Json.Boolean{db},Json.Boolean{api}]}),"")))

def session_import(paths: List<&2,String>) -> Bool:
  match paths:
    case Nil{}: False{}
    case +path <> rest:
      (String.starts_with(path,"bend-web-framework@0.1.2.0/") &&
        List.contains(~String,~String.eq,["Session.bend","Controller.bend","Contract.bend","Auth.bend"],Paths.basename(path))) ||
        session_import(rest)

# A controller can read its session without containing a single SQL block.
# Only consult PostgreSQL for such entries when the application has migrations.
def sessions(+migrations: String, nodes: List<&2,G.Node>) -> Bool:
  match nodes:
    case Nil{}: False{}
    case G.Node{+path,_,_,_,G.Imports{_,aliases}} <> rest:
      (String.ends_with(path,"/Gen/Types.bend") && (String.eq(migrations,Host.parent(Host.parent(path)) ++ "/Migrations") ||
        String.eq(migrations,Host.parent(Host.parent(path)) ++ "/Application/Migrations"))) ||
        session_import(Views.imports(aliases)) || sessions(migrations,rest)

def sql_file(name: String) -> Bool:
  String.ends_with(name,".sql")

def database(+root: String, +nodes: List<&2,G.Node>, features: Uses) -> IO(Uses):
  Uses{+db,+api,+generated} = features
  Lex.select(IO(Uses), db, _ => do IO<Uses>: return Uses{db,api,generated}, _ =>
    do IO<Uses>:
      +dir : String <- Project.migrations(root)
      entries : List<&2,String> <- Host.directory_names(dir)
      return Uses{sessions(dir,nodes) && List.any(~&2,~String,~sql_file,entries),api,generated})

def schema_module(+path: String) -> Bool:
  String.ends_with(path,"/Gen/Types.bend") || String.ends_with(path,"/Gen/Db.bend")

# A standalone SQL entry must use the application's column types even when
# none of its modules names Gen explicitly.
def with_schema(+root: String, +nodes: List<&2,G.Node>, features: Uses) -> IO(List<&2,G.Node>):
  Uses{db,_,_} = features
  +paths = names(nodes)
  Lex.select(IO(List<&2,G.Node>),db && Bool.not(List.any(~&2,~String,~(item => schema_module(item)),paths)),_ =>
    do IO<List<&2,G.Node>>:
      +app : String <- Project.root(root)
      +entries : List<&2,String> <- Host.directory_names(app)
      Lex.select(IO(List<&2,G.Node>),Bool.not(String.eq(app,root)) &&
        (List.contains(~String,~String.eq,entries,"openapi.yaml") || List.contains(~String,~String.eq,entries,"openapi.yml") ||
          List.contains(~String,~String.eq,entries,"openapi.json")),_ =>
        do IO<List<&2,G.Node>>:
          schema : List<&2,G.Node> <- G.walk_with([app ++ "/Gen/Types.bend"],paths,[],root)
          return List.append(&2,G.Node,nodes,schema), _ => do IO<List<&2,G.Node>>: return nodes),
    _ => do IO<List<&2,G.Node>>: return nodes)

def run(+root: String, entry: String, dir: String, scratch: String, modern: String, store: String) -> IO(Unit):
  do IO<Unit>:
    +path : String <- Host.canonical_path(entry)
    +initial : List<&2,G.Node> <- G.walk_with([path],[],[],root)
    +nodes : List<&2,G.Node> <- with_schema(root,initial,uses(initial,False{},False{},False{}))
    features : Uses <- database(root,nodes,uses(nodes,False{},False{},False{}))
    plan(root,path,dir,scratch,String.eq(modern,"modern"),store,nodes,features)
