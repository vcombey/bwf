import Base
import ./Sources.bend as S
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# Index generated declarations once per contract. Keep the caller's import
# alias out of this index so two controllers can name the same API differently.
def adapter(parts: String & String, prefix: String, fields: Doc.Fields) -> Doc.Fields:
  (+name,_) = parts
  (name,Json.Str{prefix ++ name}) <> fields

def member_types(items: List<&2,Json.Json>) -> List<&2,Json.Json>:
  match items:
    case Json.Arr{_ <> kind <> Nil{}} <> rest: kind <> member_types(rest)
    case _: []

def record(value: Json.Json, fields: Doc.Fields) -> Doc.Fields:
  match value:
    case Json.Arr{Json.Str{name} <> Json.Arr{items} <> Nil{}}:
      ("{" ++ name,Json.Arr{member_types(items)}) <> fields
    case _: fields

def declarations(lines: List<&2,String>, +fields: Doc.Fields) -> Json.Json:
  match lines:
    case Nil{}: Json.Obj{fields}
    case +line <> rest:
      next = Lex.select(Doc.Fields,String.starts_with(line,"def from_sql_text_"),
        _ => adapter(Text.split_first(String.drop(line,String.length("def from_sql_text_")),'('),"encode_",fields),_ =>
        Lex.select(Doc.Fields,String.starts_with(line,"def to_sql_"),
          _ => adapter(Text.split_first(String.drop(line,String.length("def to_sql_")),'('),"to_sql_",fields),_ =>
          Lex.select(Doc.Fields,String.starts_with(line,"  ") && String.contains(line,"{") &&
            String.contains(line,": ") && Bool.not(String.contains(line,"-proof:")),
            _ => record(D.constructor(Lex.Cursor{line,0n},True{}),fields),_ => fields)))
      declarations(rest,next)

def entries(value: Json.Json) -> Doc.Fields:
  match value:
    case Json.Obj{xs}: xs
    case _: []

def contracts(files: List<&2,S.FileInfo>, +sources: Json.Json) -> Json.Json:
  match files:
    case Nil{}: Json.Obj{[]}
    case S.FileInfo{+path,_,_,_,_} <> rest:
      +tail = contracts(rest,sources)
      Lex.select(Json.Json,S.contract(path),_ =>
        Json.Obj{(path,declarations(String.lines(Doc.text(Doc.get(sources,path))),[])) <> entries(tail)},_ => tail)

def imported(xs: Doc.Fields, +index: Json.Json) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case (alias,Json.Str{path}) <> rest:
      +item = Doc.get(index,path)
      +tail = imported(rest,index)
      Text.choose(Doc.Fields,Doc.exists(item),(alias,item) <> tail,tail)
    case _ <> rest: imported(rest,index)
