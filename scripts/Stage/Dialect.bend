import Base
import ./Sources.bend as S
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def text(+plan: Json.Json, key: String) -> String:
  Doc.text(Doc.get(plan,key))

def package(+plan: Json.Json, +bin: String) -> IO(Json.Json):
  +store = text(plan,"store")
  Lex.select(IO(Json.Json),String.is_empty(store),_ => do IO<Json.Json>: return Json.Null{},_ =>
    do IO<Json.Json>:
      data : String <- Host.run(bin,["package",text(plan,"project"),store,Text.choose(String,Doc.truth(Doc.get(plan,"modern")),"modern","legacy")])
      JF.parsed(Json.parse(data)))

def selection(xs: List<&2,S.FileInfo>, +root: String, +entry: String, +package: Json.Json, +result: Doc.Fields) -> Json.Json:
  match xs:
    case Nil{}: Json.Obj{result}
    case S.FileInfo{+name,_,_,_,_,_} <> rest:
      +value = Doc.get(package,String.drop(name,Nat.add(String.length(root),1n)))
      selection(rest,root,entry,package,Lex.select(Doc.Fields,String.starts_with(name,root ++ "/") && Bool.not(String.eq(name,entry)) && Doc.exists(value),
        _ => (name,value) <> result,_ => result))

def redirect(xs: Doc.Fields, +stage: String, +base: String) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case (path,v) <> rest: (S.staged(stage,base,path),v) <> redirect(rest,stage,base)

def link(paths: Json.Json, +dir: String, base: String, +file: String, bin: String) -> IO(Unit):
  match paths:
    case Json.Obj{+items}:
      Lex.select(IO(Unit),List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,items),_ => do IO<Unit>: return Unit{},_ =>
        do IO<Unit>:
          JF.write(file,Json.Obj{redirect(items,dir,base)})
          Host.command(bin,["link",dir,file]))
    case _:
      do IO<Unit>:
        return Unit{}

def module(+path: String, files: List<&2,S.FileInfo>, +dir: String, +base: String) -> String:
  match files:
    case Nil{}: ""
    case S.FileInfo{name,_,_,_,_,_} <> rest:
      Lex.select(String,String.eq(path,name),_ => S.staged(dir,base,path),_ => module(path,rest,dir,base))

def adapt(+plan: Json.Json, +files: List<&2,S.FileInfo>, +pkg: Json.Json, +tmp: String, +bin: String) -> IO(Unit):
  +root = text(plan,"project")
  +dir = text(plan,"stage")
  +base = text(plan,"base")
  do IO<Unit>:
    Lex.select(IO(Unit),Doc.truth(Doc.get(plan,"modern")),_ =>
      Host.command(bin,["stage",dir,module(root ++ "/libs/html/Html.bend",files,dir,base),module(root ++ "/libs/sql/Sql.bend",files,dir,base),
        module(root ++ "/libs/http/Transport.bend",files,dir,base)]),_ => do IO<Unit>: return Unit{})
    link(pkg,dir,base,tmp ++ "/links",bin)
