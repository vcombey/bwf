import Base
import ../Tooling/Names.bend as Names
import ../Dialect/Source.bend as Source
import ../Tooling/Document.bend as Doc
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type FileInfo is Data:
  FileInfo{path: String, source: String, syntax: String, blocks: List<&2,Json.Json>, imports: Json.Json, models: List<&2,Json.Json>}

def catalog(path: String) -> Bool:
  String.ends_with(path,".mf2.json")

def contract(+path: String) -> Bool:
  (String.ends_with(path,".json") && Bool.not(catalog(path))) || String.ends_with(path,".yaml") || String.ends_with(path,".yml")

def routes(+path: String) -> Bool:
  String.eq(path, "routes") || String.ends_with(path, "/routes")

def generated(+path: String) -> Bool:
  contract(path) || routes(path) || catalog(path) || String.ends_with(path,".css")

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

def model_end(+rest: Lex.Cursor, name: String) -> Maybe<&2, String>:
  +tail = Lex.text(Source.scan(rest,Lex.Horizontal{}))
  Text.choose(Maybe<&2,String>,String.is_empty(tail) || String.starts_with(tail,"#"),Some{name},None{})

def model_alias(+end: Lex.Cursor) -> Maybe<&2, String>:
  Lex.select(Maybe<&2,String>,Source.has_alias(end), _ =>
    +start = Source.scan(Lex.advance(Source.scan(end,Lex.Horizontal{}),2n),Lex.Horizontal{})
    +finish = Source.scan(start,Lex.Identifier{})
    +name = Source.section(start,finish)
    Lex.select(Maybe<&2,String>,Names.simple_identifier(name),_ => model_end(finish,name),_ => None{}), _ => model_end(end,"Db"))

def model_import(+line: String) -> Maybe<&2,String>:
  +after = Lex.advance(Lex.Cursor{line,0n},6n)
  +start = Source.scan(after,Lex.Horizontal{})
  Lex.select(Maybe<&2,String>,String.starts_with(line,"import") && Source.first_is_space(after) && Lex.begins(start,"Bwf.Db"),
    _ => model_alias(Lex.advance(start,6n)), _ => None{})

def add_name(alias: Maybe<&2,String>, +names: List<&2,Json.Json>) -> List<&2,Json.Json>:
  match alias:
    case None{}: names
    case Some{+s}: Text.choose(List<&2,Json.Json>,Doc.contains(names,s),names,Json.Str{s} <> names)

def aliases(lines: List<&2,String>, found: List<&2,Json.Json>) -> List<&2,Json.Json>:
  match lines:
    case Nil{}: found
    case line <> rest: aliases(rest,add_name(model_import(line),found))

def source_file(+path: String, +raw: String, +masked: Json.Json, blocks: List<&2,Json.Json>, imports: Json.Json) -> FileInfo:
  +syntax = Text.choose(String,Doc.exists(masked),Doc.text(masked),raw)
  names = Lex.select(List<&2,Json.Json>, String.contains(syntax,"Bwf.Db") && String.ends_with(path,".bend"),
    _ => aliases(String.lines(syntax),[]),_ => [])
  FileInfo{path,raw,syntax,blocks,imports,names}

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

def model_tail(line: String) -> Lex.Cursor:
  +end = Lex.advance(Source.scan(Lex.advance(Lex.Cursor{line,0n},6n),Lex.Horizontal{}),6n)
  Lex.select(Lex.Cursor,Source.has_alias(end),_ => Source.scan(Source.scan(Lex.advance(Source.scan(end,Lex.Horizontal{}),2n),Lex.Horizontal{}),Lex.Identifier{}),_ => end)

def rewrite(alias: Maybe<&2,String>, +line: String, model: String) -> String:
  match alias:
    case None{}: rewrite_path(line, Lex.advance(Lex.Cursor{line,0n},6n))
    case Some{name}: "import " ++ model ++ " as " ++ name ++ Lex.text(model_tail(line))

def import_line(+line: String, +model: String) -> String:
  +after = Lex.advance(Lex.Cursor{line,0n},6n)
  Lex.select(String,String.starts_with(line,"import") && Source.first_is_space(after),_ => rewrite(model_import(line),line,model),_ => line)

def lines(xs: List<&2,String>, +model: String) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case line <> rest: import_line(line,model) <> lines(rest,model)

def syntax(all: List<&2,FileInfo>, +generated: Json.Json, out: Doc.Fields) -> Json.Json:
  match all:
    case Nil{}: Json.Obj{out}
    case FileInfo{+path,_,masked,_,_,_} <> tail:
      syntax(tail,generated,(path,Maybe.default(&2,Json.Json,Json.field(generated,path),Json.Str{masked})) <> out)

def first(parts: String & String) -> String:
  (name,_) = parts
  name

def declarations(blocks: List<&2,Json.Json>, +imports: Json.Json, +sources: Json.Json, +fields: Doc.Fields) -> Json.Json:
  match blocks:
    case Nil{}: Json.Obj{fields}
    case Json.Str{+name} <> rest:
      +alias = first(Text.split_first(name,'.'))
      +path = Doc.text(Doc.get(imports,alias))
      declarations(rest,imports,sources,Lex.select(Doc.Fields,String.contains(name,".") && Bool.not(String.is_empty(path)),
        _ => Doc.put(fields,alias,Doc.get(sources,path)),_ => fields))
    case _ <> rest: declarations(rest,imports,sources,fields)
