import Base
import ./Sources.bend as S
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def text(+plan: Json.Json, key: String) -> String:
  Doc.text(Doc.get(plan,key))

def module(+path: String, files: List<&2,S.FileInfo>, +dir: String, +base: String) -> String:
  match files:
    case Nil{}: ""
    case S.FileInfo{name,_,_,_,_} <> rest:
      Lex.select(String,String.eq(path,name),_ => S.staged(dir,base,path),_ => module(path,rest,dir,base))

def adapt(+plan: Json.Json, +files: List<&2,S.FileInfo>, +bin: String) -> IO(Unit):
  +root = text(plan,"project")
  +dir = text(plan,"stage")
  +base = text(plan,"base")
  do IO<Unit>:
    Lex.select(IO(Unit),Doc.truth(Doc.get(plan,"modern")),_ =>
      Host.command(bin,["stage",dir,module(root ++ "/libs/html/Html.bend",files,dir,base),module(root ++ "/libs/sql/Sql.bend",files,dir,base),
        module(root ++ "/libs/http/Transport.bend",files,dir,base)]),_ => do IO<Unit>: return Unit{})
