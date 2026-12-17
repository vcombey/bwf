import Base
import ../Dialect/Source.bend as Source
import ../Tooling/Document.bend as Doc
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type FileInfo is Data:
  FileInfo{path: String, source: String, syntax: String, blocks: List<&2,Json.Json>, imports: Json.Json}

def page_module(+path: String) -> Bool:
  String.ends_with(path,"/Gen/Layout.bend") || String.ends_with(path,"/Gen/PageRouter.bend")

def module_path(+path: String) -> Bool:
  page_module(path) ||
  String.ends_with(path,"/Gen.bend") || String.ends_with(path,"/Gen/Api.bend") || String.ends_with(path,"/Gen/Db.bend") ||
    String.ends_with(path,"/Gen/Messages.bend") || String.ends_with(path,"/Gen/Routes.bend")

def catalog(+path: String) -> Bool:
  String.ends_with(path,".mf2.json") || String.ends_with(path,"/Gen/Messages.bend")

def contract(+path: String) -> Bool:
  String.ends_with(path,"/Gen.bend") || String.ends_with(path,"/Gen/Api.bend") || (String.ends_with(path,".json") && Bool.not(catalog(path))) || String.ends_with(path,".yaml") || String.ends_with(path,".yml")

def routes(+path: String) -> Bool:
  String.eq(path, "routes") || String.ends_with(path, "/routes")

def generated(+path: String) -> Bool:
  Bool.not(String.ends_with(path,".bend")) && (contract(path) || routes(path) || catalog(path) || String.ends_with(path,".css"))

def stem(parts: String & String, contract: Bool) -> String:
  (_,reversed) = parts
  +base = String.reverse(reversed)
  Text.choose(String,contract,String.join(String.split(base,'.'),"_"),base) ++ ".bend"

def output(+path: String) -> String:
  +name = Paths.basename(path)
  Lex.select(String,routes(path),_ => path ++ "_bwf.bend",_ =>
    Lex.select(String,generated(path), _ =>
      String.take(path,Nat.sub(String.length(path),String.length(name))) ++
        stem(Text.split_first(String.reverse(name),'.'),contract(path) || catalog(path)), _ => path))

def staged(+stage: String, +base: String, file: String) -> String:
  stage ++ "/" ++ String.drop(file,Nat.add(String.length(base),Text.choose(Nat,String.eq(base,"/"),0n,1n)))

def source_file(+path: String, +raw: String, +masked: Json.Json, blocks: List<&2,Json.Json>, imports: Json.Json) -> FileInfo:
  +syntax = Text.choose(String,Doc.exists(masked),Doc.text(masked),raw)
  FileInfo{path,raw,syntax,blocks,imports}

def files(rows: List<&2,Json.Json>) -> IO(List<&2,FileInfo>):
  match rows:
    case Json.Arr{Json.Str{path} <> Json.Str{raw} <> masked <> Json.Arr{blocks} <> imports <> _} <> rest:
      do IO<List<&2,FileInfo>>:
        tail : List<&2,FileInfo> <- files(rest)
        return source_file(path,raw,masked,blocks,imports) <> tail
    case Nil{}:
      do IO<List<&2,FileInfo>>:
        return []
    case _: IO.die(List<&2,FileInfo>,1,"Invalid staged module")

def rewrite_path(+line: String, +after: Lex.Cursor) -> String:
  +start = Source.scan(after,Lex.Horizontal{})
  +end = Source.path_end(start)
  +relative = Source.section(start,end)
  Lex.select(String,generated(relative),_ => String.take(line,Lex.at(start)) ++ output(relative) ++ Lex.text(end),_ => line)

def import_line(+line: String) -> String:
  +after = Lex.advance(Lex.Cursor{line,0n},6n)
  Lex.select(String,String.starts_with(line,"import") && Source.first_is_space(after),_ => rewrite_path(line,after),_ => line)

def lines(xs: List<&2,String>) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case line <> rest: import_line(line) <> lines(rest)

def syntax(all: List<&2,FileInfo>, +generated: Json.Json, out: Doc.Fields) -> Json.Json:
  match all:
    case Nil{}: Json.Obj{out}
    case FileInfo{+path,_,masked,_,_} <> tail:
      syntax(tail,generated,(path,Maybe.default(&2,Json.Json,Json.field(generated,path),Json.Str{masked})) <> out)
