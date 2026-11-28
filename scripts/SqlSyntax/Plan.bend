import Base
import ./Graph.bend as G
import ../Tooling/JsonFile.bend as JF
import ./Views.bend as Views
import ../Stage/Sources.bend as S
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def libraries(+root: String) -> Doc.Fields:
  [("Text",Json.Str{root ++ "/libs/http/Text.bend"}),("Url",Json.Str{root ++ "/libs/openapi/Url.bend"}),
   ("Route",Json.Str{root ++ "/src/Bwf/Route.bend"}),("Contract",Json.Str{root ++ "/src/Bwf/Contract.bend"}),
   ("Controller",Json.Str{root ++ "/src/Bwf/Controller.bend"}),("Router",Json.Str{root ++ "/src/Bwf/Router.bend"}),
   ("Http",Json.Str{root ++ "/libs/http/Http.bend"}),("Html",Json.Str{root ++ "/libs/html/Html.bend"}),("Json",Json.Str{root ++ "/libs/json/Json.bend"})]

type Uses is Data:
  Uses{db: Bool, api: Bool, generated: Bool}

def uses(xs: List<&2,G.Node>, db: Bool, api: Bool, generated: Bool) -> Uses:
  match xs:
    case Nil{}: Uses{db,api,generated}
    case G.Node{+path,_,+masked,records,_} <> rest:
      model = Lex.select(Bool,String.contains(masked,"Bwf.Db"),_ =>
        Bool.not(List.is_empty(&2,Json.Json,S.aliases(String.lines(masked),[]))),_ => False{})
      uses(rest, db || model || Bool.not(List.is_empty(&2,Json.Json,records)), api || S.contract(path), generated || S.generated(path))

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

def relative(xs: Doc.Fields, +dir: String) -> Doc.Fields:
  match xs:
    case (alias,Json.Str{path}) <> rest: (alias,Json.Str{Paths.relative(dir,path)}) <> relative(rest,dir)
    case _: []

def contracts(xs: List<&2,G.Node>, +libs: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case G.Node{+path,source,_,_,_} <> rest:
      +tail = contracts(rest,libs)
      Lex.select(Doc.Fields,S.contract(path),_ => (path,Json.Arr{[Json.Str{source},Json.Obj{relative(libs,Host.parent(path))}]}) <> tail,_ => tail)

def views(xs: List<&2,G.Node>, +signatures: List<&2,Views.Signature>) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case G.Node{+path,+source,syntax,_,G.Imports{_,aliases}} <> rest:
      +tail = views(rest,signatures)
      Lex.select(Doc.Fields,String.ends_with(path,".bsx"),_ =>
        (path,Json.Arr{[Views.metadata(Views.find_module(signatures,path),syntax,signatures),Json.Obj{aliases},Json.Str{source}]}) <> tail,_ => tail)

def row(node: G.Node) -> Json.Json:
  Json.Arr{G.descriptor(node)}

def plan(+root: String, +entry: String, +dir: String, +scratch: String, +modern: Bool, +store: String, +original: List<&2,G.Node>, features: Uses) -> IO(Unit):
  Uses{+db,+api,+generated} = features
  +libs = libraries(root)
  +more = List.append(&2,String,Text.choose(List<&2,String>,db,[root ++ "/libs/sql/Sql.bend",root ++ "/libs/http/Text.bend"],[]),
    Text.choose(List<&2,String>,api,Views.imports(libs),[]))
  Lex.select(IO(Unit),Bool.not(db || generated || modern) && String.is_empty(store), _ => IO.print(Json.quote(entry)), _ =>
    do IO<Unit>:
      extra : List<&2,G.Node> <- G.walk(more,names(original),[])
      +all : List<&2,G.Node> = List.append(&2,G.Node,original,extra)
      +base : String = ancestor(names(all),Paths.parts(Host.parent(entry)))
      +modules : List<&2,Views.Signature> = Views.declarations(original,Views.visible(original))
      JF.write(scratch ++ "/plan",Json.Obj{[("project",Json.Str{root}),("stage",Json.Str{dir}),("base",Json.Str{base}),("entry",Json.Str{entry}),
        ("files",Json.Arr{Doc.map2(~G.Node,~Json.Json,~row,all)}),("modern",Json.Boolean{modern}),("store",Json.Str{store})]})
      JF.write(scratch ++ "/views",Json.Obj{views(original,modules)})
      JF.write(scratch ++ "/contracts",Json.Obj{contracts(original,libs)})
      IO.print(Result.default(&2,&2,String,String,Json.render(Json.Arr{[Json.Str{S.output(S.staged(dir,base,entry))},Json.Boolean{db},Json.Boolean{api}]}),"")))

def run(+root: String, entry: String, dir: String, scratch: String, modern: String, store: String) -> IO(Unit):
  do IO<Unit>:
    +path : String <- Host.canonical_path(entry)
    +nodes : List<&2,G.Node> <- G.walk([path],[],[])
    plan(root,path,dir,scratch,String.eq(modern,"modern"),store,nodes,uses(nodes,False{},False{},False{}))
