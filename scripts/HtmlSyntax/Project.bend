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
  FormKey{path: String, position: String, kind: String}

def provider(xs: Doc.Fields) -> List<&2,Text.Field>:
  match xs:
    case (+name,Json.Str{+path}) <> rest:
      +tail = provider(rest)
      Text.choose(List<&2,Text.Field>,String.ends_with(path,"/Gen/Types.bend"),Text.Field{"alias",name} <> tail,
        Text.choose(List<&2,Text.Field>,String.ends_with(path,"/Form.bend"),Text.Field{"formAlias",name} <> tail,tail))
    case _: []

def issue(-A: Type, path: String, source: String, at: Nat, message: String) -> IO(A):
  IO.die(A,1,Source.at(path,source,at) ++ ": " ++ message)

def parsed(result: P.Parsed, +path: String, +source: String, +meta: Json.Json, entities: Json.Json) -> IO(Module):
  match result:
    case P.Invalid{at,msg}: issue(Module,path,source,at,msg)
    case P.Parsed{nodes,_}:
      +routes = Doc.get(meta,"routes")
      +rewrite_urls = Bool.not(Forms.no_routes(routes)) && Bool.not(Urls.shadowed(source))
      view : R.View = R.View{source,Doc.items(Doc.get(meta,"functions")),Doc.items(Doc.get(meta,"scopes")),routes,entities,[],rewrite_urls,provider(Forms.route_fields(Doc.get(meta,"imports")))}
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

def calls(xs: List<&2,Json.Json>, +path: String, +imports: Json.Json, +nested: Bool) -> List<&2,Call>:
  match xs:
    case Json.Arr{Json.Str{name} <> form <> Nil{}} <> rest:
      target(Text.split_first(name,'.'),path,imports,form) <> calls(rest,path,imports,nested)
    case Json.Arr{Json.Number{at} <> Json.Str{kind} <> Nil{}} <> rest:
      +tail = calls(rest,path,imports,nested)
      Text.choose(List<&2,Call>,nested,FormKey{path,at,kind} <> tail,tail)
    case _: []

def render_result(result: R.ResultOf(R.Piece), path: String, view: R.View) -> IO(R.Piece):
  match result:
    case Fail{R.At{at,msg}}: issue(R.Piece,path,R.source(view),at,msg)
    case Done{piece}:
      do IO<R.Piece>:
        return piece

def references(piece: R.Piece, path: String, imports: Json.Json, nested: Bool) -> List<&2,Call>:
  R.Piece{_,refs} = piece
  calls(refs,path,imports,nested)

def code(piece: R.Piece) -> Json.Json:
  R.Piece{source,_} = piece
  Json.Str{source}

def scope(span: Json.Json, +path: String, nodes: List<&2,P.Node>, +view: R.View, imports: Json.Json, form: Json.Json) -> IO(List<&2,Call>):
  match span:
    case Json.Arr{start <> end <> Nil{}}:
      do IO<List<&2,Call>>:
        piece : R.Piece <- render_result(R.render(nodes,R.Code{Scope.offset(start),Scope.offset(end)},view,form),path,view)
        return references(piece,path,imports,True{})
    case _:
      do IO<List<&2,Call>>:
        return []

def nested(module: Maybe<&2,Module>, name: String, form: Json.Json) -> IO(List<&2,Call>):
  match module:
    case None{}:
      do IO<List<&2,Call>>:
        return []
    case Some{Module{path,nodes,view,spans,imports}}: scope(Doc.get(spans,name),path,nodes,view,imports,form)

type Checks is Data:
  Checks{seen: List<&2,String>, bindings: Doc.Fields}

def remember(state: Checks, +path: String, +at: String, +key: String) -> IO(Checks):
  Checks{seen,+bindings} = state
  +fields = Forms.route_fields(Doc.get(Json.Obj{bindings},path))
  +old = Doc.text(Doc.get(Json.Obj{fields},at))
  Lex.select(IO(Checks),String.is_empty(old) || String.eq(old,key),_ =>
    do IO<Checks>:
      return Checks{seen,Doc.put(bindings,path,Json.Obj{Doc.put(fields,at,Json.Str{key})})},
    _ => IO.die(Checks,1,path ++ ": conflicting form control types " ++ old ++ " and " ++ key))

@unsafe
def check(todo: List<&2,Call>, +all: List<&2,Module>, state: Checks) -> IO(Checks):
  match todo:
    case Nil{}: do IO<Checks>: return state
    case FormKey{path,at,kind} <> rest:
      do IO<Checks>:
        next : Checks <- remember(state,path,at,kind)
        check(rest,all,next)
    case Call{+path,+name,+form} <> +rest:
      Checks{+seen,+bindings} = state
      key : Json.Json = Json.Arr{[Json.Str{path},Json.Str{name},form]}
      +id = Result.default(&2,&2,String,String,Json.render(key),"")
      Lex.select(IO(Checks), List.contains(~String,~String.eq,seen,id), _ => check(rest,all,Checks{seen,bindings}), _ =>
        do IO<Checks>:
          more : List<&2,Call> <- nested(find(all,path),name,form)
          check(List.append(&2,Call,more,rest),all,Checks{id <> seen,bindings}))

def bound_fields(xs: Doc.Fields) -> List<&2,Text.Field>:
  match xs:
    case Nil{}: []
    case (at,kind) <> rest: Text.Field{at,Doc.text(kind)} <> bound_fields(rest)

def render(+path: String, nodes: List<&2,P.Node>, +view: R.View) -> IO(R.Piece):
  render_result(R.render(nodes,R.Code{0n,String.length(R.source(view))},view,Json.Null{}),path,view)

# Only a component used inside another function's form needs a second render.
def components(rows: List<&2,Module>, +bindings: Json.Json, +output: Doc.Fields) -> IO(Doc.Fields):
  match rows:
    case Nil{}: do IO<Doc.Fields>: return output
    case Module{+path,nodes,view,_,_} <> +rest:
      +items = Doc.get(bindings,path)
      Lex.select(IO(Doc.Fields),Doc.exists(items),_ =>
        do IO<Doc.Fields>:
          piece : R.Piece <- render(path,nodes,R.with_bindings(view,bound_fields(Forms.route_fields(items))))
          components(rest,bindings,Doc.put(output,path,code(piece))),_ => components(rest,bindings,output))

def compile(rows: List<&2,Module>, +all: List<&2,Module>, state: Checks, output: Doc.Fields) -> IO(Doc.Fields):
  match rows:
    case Nil{}:
      Checks{_,bindings} = state
      components(all,Json.Obj{bindings},output)
    case Module{+path,nodes,view,_,imports} <> rest:
      do IO<Doc.Fields>:
        +piece : R.Piece <- render(path,nodes,view)
        next : Checks <- check(references(piece,path,imports,False{}),all,state)
        compile(rest,all,next,(path,code(piece)) <> output)

def lower(input: Json.Json, entities: Json.Json) -> IO(Json.Json):
  match input:
    case Json.Obj{rows}:
      do IO<Json.Json>:
        +all : List<&2,Module> <- modules(rows,entities)
        result : Doc.Fields <- compile(all,all,Checks{[],[]},[])
        return Json.Obj{result}
    case _: IO.die(Json.Json,1,"Expected an HTML module graph")
