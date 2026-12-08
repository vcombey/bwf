import Base
import ../Tooling/Binary.bend as Binary
import ./Sources.bend as S
import ./Dialect.bend as Dialect
import ../Tooling/JsonFile.bend as JF
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Channel.bend as Channel
import ../Tooling/SourceText.bend as SourceText
import ../HtmlSyntax/Forms.bend as Forms
import ../HtmlSyntax/Imports.bend as HtmlImports
import ../HtmlSyntax/Urls.bend as Urls
import ../SqlMetadata/Client.bend as Db
import ../SqlSyntax/Module.bend as SqlModule
import ../SqlSyntax/Parser.bend as SqlParser
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Layout is Data:
  Layout{project: String, dir: String, base: String, libs: String, generated: Json.Json, forms: Json.Json}

type Prepared is Data:
  Prepared{sources: Doc.Fields, positions: Doc.Fields}

def union(xs: Json.Json, rest: Doc.Fields) -> Doc.Fields:
  match xs:
    case Json.Obj{items}: List.append(&2,Sigma<&2,&2,String,_ => Json.Json>,items,rest)
    case _: rest

def add(row: Json.Json, path: String, state: Prepared) -> IO(Prepared):
  match row state:
    case Json.Arr{source <> locations <> Nil{}} Prepared{files,positions}:
      do IO<Prepared>:
        return Prepared{(path,source) <> files,union(locations,positions)}
    case _ _: IO.die(Prepared,1,"Invalid TypedSQL staging reply")

def scan_text(scan: SqlModule.Scan) -> String:
  match scan:
    case SqlModule.Scan{text, _}: text

def masked_queries(queries: SqlParser.Queries, source: String, fallback: String) -> String:
  match queries:
    case SqlParser.Queries{blocks}: scan_text(SqlModule.masked(blocks, source, 0n, [], []))
    case _: fallback

def masked_syntax(+source: String, fallback: String) -> String:
  masked_queries(SqlParser.source_scan(source, Lex.Cursor{source, 0n}, []), source, fallback)

def lower(files: List<&2,S.FileInfo>, +layout: Layout, +sources: Json.Json, +models: Json.Json, pending: Prepared) -> Db.Session<Prepared>:
  match files:
    case Nil{}: Db.Session.pure(Prepared,pending)
    case S.FileInfo{_,_,_,Nil{},_,_} <> rest: lower(rest,layout,sources,models,pending)
    case S.FileInfo{+path,text,+syntax,+blocks,+imports,names} <> rest:
      Layout{project,dir,base,libs,+generated,_} = layout
      +parent = Host.parent(S.staged(dir,base,path))
      +found = Json.field(generated,path)
      +body = Doc.text(Maybe.default(&2,Json.Json,found,Json.Str{text}))
      +clean = Lex.select(String,Maybe.is_some(&2,Json.Json,found),_ => masked_syntax(body,syntax),_ => syntax)
      request : Json.Json = Json.Obj{[("path",Json.Str{path}),("source",Json.Str{body}),("syntax",Json.Str{clean}),("root",Json.Str{project}),
        ("directory",Json.Str{parent}),("libs",Json.Str{libs}),("records",Json.Arr{blocks}),("modelAliases",Json.Arr{names}),("models",models),
        ("modules",S.declarations(blocks,imports,sources,[])),("aliases",imports)]}
      do Db.Session<Prepared>:
        Db.lift(Unit,Host.command("mkdir",["-p","--",parent]))
        result : Json.Json <- Db.ask([Json.Str{"stage"},request])
        next : Prepared <- Db.lift(Prepared,add(result,path,pending))
        lower(rest,layout,sources,models,next)

def model_file(libs: String) -> String:
  libs ++ "/sql/BwfGeneratedModels.bend"

def models(value: Json.Json, +libs: String) -> IO(Json.Json):
  match value:
    case Json.Arr{Json.Str{source} <> fields <> Nil{}}:
      do IO<Json.Json>:
        Host.command("mkdir",["-p","--",libs ++ "/sql"])
        Host.write(model_file(libs),source)
        return fields
    case _: IO.die(Json.Json,1,"Invalid model catalog")

def catalog(needed: Bool, libs: String) -> Db.Session<Json.Json>:
  match needed:
    case True{}:
      do Db.Session<Json.Json>:
        result : Json.Json <- Db.ask([Json.Str{"models"}])
        Db.lift(Json.Json,models(result,libs))
    case False{}: Db.Session.pure(Json.Json,Json.Null{})

def required(xs: List<&2,S.FileInfo>, +check_blocks: Bool) -> Bool:
  match xs:
    case Nil{}: False{}
    case S.FileInfo{_,_,_,blocks,_,names} <> rest:
      Bool.not(List.is_empty(&2,Json.Json,names)) || check_blocks && Bool.not(List.is_empty(&2,Json.Json,blocks)) || required(rest,check_blocks)

def completed(reply: Channel.Channel & Prepared) -> IO(Prepared):
  (worker,state) = reply
  do IO<Prepared>:
    Channel.close(worker)
    return state

def prepare(+files: List<&2,S.FileInfo>, +layout: Layout, tool: String, sources: Json.Json) -> IO(Prepared):
  Layout{_,_,_,libs,_,_} = layout
  action : Db.Session<Prepared> = do Db.Session<Prepared>:
    _ : Json.Json <- Db.ask([Json.Str{"exec"},Json.Str{"set standard_conforming_strings = on"}])
    fields : Json.Json <- catalog(required(files,False{}),libs)
    lower(files,layout,sources,fields,Prepared{[],[]})
  do IO<Prepared>:
    url : String <- Host.environment("DATABASE_URL","")
    worker : Channel.Channel <- Db.open(tool,url)
    reply : Channel.Channel & Prepared <- Db.Session.run(Prepared,action,worker)
    completed(reply)

def success(result: U32 & (String & String)) -> Bool:
  match result:
    case (0,_): True{}
    case _: False{}

def directory(path: String) -> IO(Bool):
  do IO<Bool>:
    status : U32 & (String & String) <- IO.try(U32 & (String & String), Process.run("test",["-d",path],"",1024,10000))
    return success(status)

def effects(+folder: String, +target: String) -> IO(Unit):
  +source = folder ++ "/effs"
  +dest = target ++ "/effs"
  do IO<Unit>:
    found : Bool <- directory(source)
    Lex.select(IO(Unit),found,_ =>
      do IO<Unit>:
        copied : Bool <- directory(dest)
        Lex.select(IO(Unit),copied,_ => do IO<Unit>: return Unit{},_ => Host.command("cp",["-R","-L","--",source,dest])),_ => do IO<Unit>: return Unit{})

def stylesheet(tool: String, path: String) -> IO(String):
  do IO<String>:
    css : String <- Host.run(tool,["stylesheet",path])
    return "import Base\n\ndef content() -> String:\n  " ++ Json.quote(css) ++ "\n"

def first_line_length(parts: String & String) -> Nat & String:
  (first, rest) = parts
  (Nat.add(String.length(first), 1n), rest)

def strip_first_line(text: String) -> Nat & String:
  first_line_length(Text.split_first(text, '\n'))

def url_error_shifted(parts: Nat & String, +path: String, +text: String, +pos: Nat, +msg: String) -> IO(String):
  (+drop, +body) = parts
  Lex.select(IO(String), Nat.is_ge(pos, drop),
    _ => IO.die(String, 1, SourceText.at(path, body, Nat.sub(pos, drop)) ++ ": " ++ msg),
    _ => IO.die(String, 1, SourceText.at(path, text, pos) ++ ": " ++ msg))

def url_error(+path: String, +text: String, +pos: Nat, +msg: String, sql_prefixed: Bool) -> IO(String):
  match sql_prefixed:
    case False{}: IO.die(String, 1, SourceText.at(path, text, pos) ++ ": " ++ msg)
    case True{}: url_error_shifted(strip_first_line(text), path, text, pos, msg)

def rewritten_bend(result: Urls.ResultOf(String), +path: String, +code: String, +sql_prefixed: Bool) -> IO(String):
  match result:
    case Done{rewritten}:
      do IO<String>:
        return rewritten
    case Fail{Urls.At{pos, msg}}: url_error(path, code, pos, msg, sql_prefixed)

def bend_urls(+path: String, +code: String, imports: Json.Json, forms: Json.Json, +sql_prefixed: Bool) -> IO(String):
  +routes = HtmlImports.routes(HtmlImports.fields(imports), forms, Json.Null{})
  Lex.select(IO(String), String.ends_with(path, ".bend") && Bool.not(Forms.no_routes(routes)),
    _ => rewritten_bend(Urls.rewrite_module(code, routes), path, code, sql_prefixed),
    _ =>
      do IO<String>:
        return code)

def write(files: List<&2,S.FileInfo>, +layout: Layout, +lowered: Json.Json, +asset: String) -> IO(Unit):
  match files:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case S.FileInfo{+path,+source,_,_,+imports,_} <> rest:
      Layout{_,dir,base,+libs,+generated,+forms} = layout
      +target = S.output(S.staged(dir,base,path))
      +parent = Host.parent(target)
      +sql_file = Json.field(lowered,path)
      do IO<Unit>:
        exists : Bool <- Host.is_file(target)
        Lex.select(IO(Unit),exists,_ => IO.die(Unit,1,"Multiple sources produce " ++ S.output(path)),_ => do IO<Unit>: return Unit{})
        Host.command("mkdir",["-p","--",parent])
        +code : String <- Lex.select(IO(String),String.ends_with(path,".css"),_ => stylesheet(asset,path),_ =>
          bend_urls(path,
            Doc.text(Maybe.default(&2,Json.Json,sql_file,
              Maybe.default(&2,Json.Json,Json.field(generated,path),Json.Str{source}))),
            imports, forms, Maybe.is_some(&2,Json.Json,sql_file)))
        Host.write(target,String.join(S.lines(String.lines(code),Paths.relative(parent,model_file(libs))),"\n"))
        effects(Host.parent(path),parent)
        write(rest,layout,lowered,asset)

def finish(state: Prepared, files: List<&2,S.FileInfo>, layout: Layout, asset: String) -> IO(Unit):
  Prepared{sources,positions} = state
  do IO<Unit>:
    write(files,layout,Json.Obj{sources},asset)
    JsonIO.write(Json.Obj{positions})

def local(files: List<&2,S.FileInfo>, +packaged: Json.Json) -> List<&2,S.FileInfo>:
  match files:
    case Nil{}: []
    case +file <> rest:
      S.FileInfo{path,_,_,_,_,_} = file
      +tail = local(rest,packaged)
      Text.choose(List<&2,S.FileInfo>,Doc.exists(Doc.get(packaged,path)),tail,file <> tail)

def render(views: Json.Json, +root: String, +tmp: String, supplied: Bool) -> IO(Json.Json):
  match views:
    case Json.Obj{_ <> _}:
      do IO<Json.Json>:
        Lex.select(IO(Unit),supplied,_ => do IO<Unit>: return Unit{},_ => JF.write(tmp ++ "/forms",Json.Obj{[]}))
        data : String <- Host.run(root ++ "/scripts/bend-tool",["HtmlSyntax","--views",tmp ++ "/views",tmp ++ "/forms",root ++ "/scripts/HtmlSyntax/entities.json"])
        JF.parsed(Json.parse(data))
    case _:
      do IO<Json.Json>:
        return Json.Null{}

def catalogs(files: List<&2,S.FileInfo>, +root: String, +generated: Doc.Fields) -> IO(Doc.Fields):
  match files:
    case Nil{}:
      do IO<Doc.Fields>:
        return generated
    case S.FileInfo{+path,source,_,_,_,_} <> +rest:
      Lex.select(IO(Doc.Fields),S.catalog(path),_ =>
        do IO<Doc.Fields>:
          result : U32 & (String & String) <- IO.try(U32 & (String & String),
            Process.run("bun",[root ++ "/scripts/I18n/compile.mjs",path],source,67108864,120000))
          code : String <- Host.process_result(result)
          catalogs(rest,root,(path,Json.Str{code}) <> generated),
        _ => catalogs(rest,root,generated))

def artifacts(+root: String, +tmp: String, files: List<&2,S.FileInfo>) -> IO(Json.Json):
  do IO<Json.Json>:
    +views : Json.Json <- JF.read(tmp ++ "/views")
    +contracts : Bool <- Host.is_file(tmp ++ "/generated")
    source : Json.Json <- Lex.select(IO(Json.Json),contracts,_ => JF.read(tmp ++ "/generated"),_ => do IO<Json.Json>: return Json.Null{})
    rendered : Json.Json <- render(views,root,tmp,contracts)
    result : Doc.Fields <- catalogs(files,root,union(rendered,union(source,[])))
    return Json.Obj{result}

def planned(+tmp: String) -> IO(Unit):
  do IO<Unit>:
    +input : Json.Json <- JF.read(tmp ++ "/plan")
    +root : String = Dialect.text(input,"project")
    +dir : String = Dialect.text(input,"stage")
    +base : String = Dialect.text(input,"base")
    +all : List<&2,S.FileInfo> <- S.files(Doc.items(Doc.get(input,"files")))
    +dialect : String <- Lex.select(IO(String),Doc.truth(Doc.get(input,"modern")) || Bool.not(String.is_empty(Dialect.text(input,"store"))),
      _ => Binary.path(root,"Dialect"),_ => do IO<String>: return "")
    pack : Json.Json <- Dialect.package(input,dialect)
    +pkg : Json.Json = Dialect.selection(all,root,Dialect.text(input,"entry"),pack,[])
    +files : List<&2,S.FileInfo> = local(all,pkg)
    +generated : Json.Json <- artifacts(root,tmp,files)
    has_forms : Bool <- Host.is_file(tmp ++ "/forms")
    forms : Json.Json <- Lex.select(IO(Json.Json),has_forms,_ => JF.read(tmp ++ "/forms"),_ => do IO<Json.Json>: return Json.Null{})
    +layout : Layout = Layout{root,dir,base,S.staged(dir,base,root ++ "/libs"),generated,forms}
    state : Prepared <- Lex.select(IO(Prepared),required(files,True{}),_ =>
      do IO<Prepared>:
        meta : String <- Binary.path(root,"SqlMetadata")
        prepare(files,layout,meta,S.syntax(all,generated,[])),_ => do IO<Prepared>: return Prepared{[],[]})
    asset : String <- Binary.path(root,"Assets")
    finish(state,files,layout,asset)
    Dialect.adapt(input,all,pkg,tmp,dialect)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "--prepared" <> tmp <> Nil{}: planned(tmp)
    case _: IO.die(Unit,1,"Expected a prepared source graph")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
