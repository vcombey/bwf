import Base
import ./Parser.bend as P
import ./Render.bend as R
import ./Forms.bend as Forms
import ./Urls.bend as Urls
import ./Scope.bend as Scope
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../Tooling/SourceText.bend as Source
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Module is Data:
  Module{path: String, nodes: List<&2,P.Node>, view: R.View, components: Json.Json, imports: Json.Json}

type Call is Data:
  Call{path: String, name: String, form: Json.Json}

def issue(-A: Type, path: String, source: String, at: Nat, message: String) -> IO(A):
  IO.die(A,1,Source.at(path,source,at) ++ ": " ++ message)

def parsed(result: P.Parsed, +path: String, +source: String, +meta: Json.Json, entities: Json.Json) -> IO(Module):
  match result:
    case P.Invalid{at,msg}: issue(Module,path,source,at,msg)
    case P.Parsed{nodes,_}:
      +routes = Doc.get(meta,"routes")
      +rewrite_urls = Bool.not(Forms.no_routes(routes)) && Bool.not(Urls.shadowed(source))
      view : R.View = R.View{source,Doc.items(Doc.get(meta,"functions")),Doc.items(Doc.get(meta,"scopes")),routes,entities,rewrite_urls}
      do IO<Module>:
        return Module{path,nodes,view,Doc.get(meta,"components"),Doc.get(meta,"imports")}

def modules(rows: Doc.Fields, +entities: Json.Json) -> IO(List<&2,Module>):
  match rows:
    case Nil{}:
      do IO<List<&2,Module>>:
        return []
    case (path,+meta) <> rest:
      +source = Doc.text(Doc.get(meta,"source"))
      do IO<List<&2,Module>>:
        head : Module <- parsed(P.parse(P.BendCode{0n,0n,True{},False{}},Lex.Cursor{source,0n}),path,source,meta,entities)
        tail : List<&2,Module> <- modules(rest,entities)
        return head <> tail

def find(xs: List<&2,Module>, +path: String) -> Maybe<&2,Module>:
  match xs:
    case Nil{}: None{}
    case +m <> rest:
      Module{name,_,_,_,_} = m
      Lex.select(Maybe<&2,Module>,String.eq(path,name),_ => Some{m},_ => find(rest,path))

def target(parts: String & String, +path: String, imports: Json.Json, form: Json.Json) -> Call:
  (+first,+more) = parts
  match more:
    case SNil{}: Call{path,first,form}
    case _: Call{Doc.text(Doc.get(imports,first)),more,form}

def calls(xs: List<&2,Json.Json>, +path: String, +imports: Json.Json) -> List<&2,Call>:
  match xs:
    case Json.Arr{Json.Str{name} <> form <> Nil{}} <> rest:
      target(Text.split_first(name,'.'),path,imports,form) <> calls(rest,path,imports)
    case _: []

def render_result(result: R.ResultOf(R.Piece), path: String, view: R.View) -> IO(R.Piece):
  match result:
    case Fail{R.At{at,msg}}: issue(R.Piece,path,R.source(view),at,msg)
    case Done{piece}:
      do IO<R.Piece>:
        return piece

def references(piece: R.Piece, path: String, imports: Json.Json) -> List<&2,Call>:
  R.Piece{_,refs} = piece
  calls(refs,path,imports)

def code(piece: R.Piece) -> Json.Json:
  R.Piece{source,_} = piece
  Json.Str{source}

def scope(span: Json.Json, +path: String, nodes: List<&2,P.Node>, +view: R.View, imports: Json.Json, form: Json.Json) -> IO(List<&2,Call>):
  match span:
    case Json.Arr{start <> end <> Nil{}}:
      do IO<List<&2,Call>>:
        piece : R.Piece <- render_result(R.render(nodes,R.Code{Scope.offset(start),Scope.offset(end)},view,form),path,view)
        return references(piece,path,imports)
    case _:
      do IO<List<&2,Call>>:
        return []

def nested(module: Maybe<&2,Module>, name: String, form: Json.Json) -> IO(List<&2,Call>):
  match module:
    case None{}:
      do IO<List<&2,Call>>:
        return []
    case Some{Module{path,nodes,view,spans,imports}}: scope(Doc.get(spans,name),path,nodes,view,imports,form)

@unsafe
def check(todo: List<&2,Call>, +all: List<&2,Module>, +seen: List<&2,String>) -> IO(List<&2,String>):
  match todo:
    case Nil{}:
      do IO<List<&2,String>>:
        return seen
    case Call{+path,+name,+form} <> +rest:
      key : Json.Json = Json.Arr{[Json.Str{path},Json.Str{name},Doc.get(form,"name"),Doc.get(form,"allowed")]}
      +id = Result.default(&2,&2,String,String,Json.render(key),"")
      Lex.select(IO(List<&2,String>), List.contains(~String,~String.eq,seen,id), _ => check(rest,all,seen), _ =>
        do IO<List<&2,String>>:
          more : List<&2,Call> <- nested(find(all,path),name,form)
          check(List.append(&2,Call,more,rest),all,id <> seen))

def compile(rows: List<&2,Module>, +all: List<&2,Module>, seen: List<&2,String>) -> IO(Doc.Fields):
  match rows:
    case Nil{}:
      do IO<Doc.Fields>:
        return []
    case Module{+path,nodes,+view,_,imports} <> rest:
      do IO<Doc.Fields>:
        +piece : R.Piece <- render_result(R.render(nodes,R.Code{0n,String.length(R.source(view))},view,Json.Null{}),path,view)
        next : List<&2,String> <- check(references(piece,path,imports),all,seen)
        tail : Doc.Fields <- compile(rest,all,next)
        return (path,code(piece)) <> tail

def lower(input: Json.Json, entities: Json.Json) -> IO(Json.Json):
  match input:
    case Json.Obj{rows}:
      do IO<Json.Json>:
        +all : List<&2,Module> <- modules(rows,entities)
        result : Doc.Fields <- compile(all,all,[])
        return Json.Obj{result}
    case _: IO.die(Json.Json,1,"Expected a BSX module graph")
