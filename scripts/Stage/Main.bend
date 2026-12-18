import Base
import ../Tooling/Profile.bend as Profile
import ../Tooling/Process.bend as Child
import ../Tooling/Binary.bend as Binary
import ../Tooling/Hash.bend as Hash
import ./Sources.bend as S
import ./Actions.bend as Actions
import ./Session.bend as Session
import ./Parameters.bend as Parameters
import ./Projections.bend as Projections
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

def short_task(+imports: Json.Json, root: String, source: String) -> Bool:
  +action = Doc.text(Doc.get(imports,"Action"))
  (String.eq(action,root ++ "/src/Bwf/Action.bend") || String.eq(action,"bend-web-framework@0.1.2.0/Action.bend")) &&
    String.contains(source,"do Action.Task:")

def lower(files: List<&2,S.FileInfo>, +layout: Layout, +sources: Json.Json, +models: Json.Json, +index: Json.Json, pending: Prepared, cache: Projections.Cache) -> Db.Session<Prepared>:
  match files:
    case Nil{}: Db.Session.pure(Prepared,pending)
    case S.FileInfo{_,_,_,Nil{},_} <> rest: lower(rest,layout,sources,models,index,pending,cache)
    case S.FileInfo{+path,text,+syntax,+blocks,+imports} <> rest:
      Layout{+project,+dir,base,libs,+generated,forms} = layout
      +parent = Host.parent(S.staged(dir,base,path))
      +found = Json.field(generated,path)
      +raw = Doc.text(Maybe.default(&2,Json.Json,found,Json.Str{text}))
      +mask = Lex.select(String,Maybe.is_some(&2,Json.Json,found),_ => masked_syntax(raw,syntax),_ => syntax)
      +task = short_task(imports,project,raw)
      +body = Lex.select(String,task,_ => Actions.lower(raw,mask),_ => raw)
      +clean = Lex.select(String,task,_ => masked_syntax(body,mask),_ => mask)
      +shared = Doc.get(generated,"$shared")
      +labels = Text.choose(Json.Json,Doc.exists(shared),Doc.get(shared,"fields"),models)
      +prepared = Projections.records(blocks,Projections.Input{clean,imports,sources,labels},cache,[])
      +module = Doc.text(Doc.get(shared,"path"))
      +provider = Lex.select(String,String.is_empty(module),_ => "",_ => Paths.relative(Host.parent(path),module))
      request : Json.Json = Json.Obj{[("path",Json.Str{path}),("source",Json.Str{body}),("syntax",Json.Str{clean}),("root",Json.Str{project}),
        ("directory",Json.Str{parent}),("sqlModule",Json.Str{Paths.relative(parent,dir ++ "/BwfSession/Sql.bend")}),("libs",Json.Str{libs}),("projections",Projections.values(prepared)),("provider",Json.Str{provider}),("parameters",Json.Obj{("$shared",shared) <> Parameters.imported(Parameters.entries(imports),index)}),("aliases",imports)]}
      do Db.Session<Prepared>:
        result : Json.Json <- Db.ask([Json.Str{"stage"},request])
        next : Prepared <- Db.lift(Prepared,add(result,path,pending))
        lower(rest,layout,sources,models,index,next,Projections.next(prepared))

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

def needs_models(xs: List<&2,S.FileInfo>) -> Bool:
  match xs:
    case Nil{}: False{}
    case S.FileInfo{path,_,_,_,_} <> rest:
      String.ends_with(path,"/Gen/Db.bend") || needs_models(rest)

def completed(reply: Channel.Channel & Prepared) -> IO(Prepared):
  (worker,state) = reply
  do IO<Prepared>:
    Channel.close(worker)
    return state

def remaining(files: List<&2,S.FileInfo>, +cached: Json.Json) -> List<&2,S.FileInfo>:
  match files:
    case Nil{}: []
    case +file <> rest:
      S.FileInfo{path,_,_,_,_} = file
      +tail = remaining(rest,cached)
      Text.choose(List<&2,S.FileInfo>,Doc.exists(Doc.get(cached,path)),tail,file <> tail)

def prepare(+files: List<&2,S.FileInfo>, +layout: Layout, tool: String, url: String, +sources: Json.Json, +initial: Prepared) -> IO(Prepared):
  Layout{root,dir,_,libs,_,_} = layout
  Prepared{cached,_} = initial
  action : Db.Session<Prepared> = do Db.Session<Prepared>:
    _ : Json.Json <- Db.ask([Json.Str{"exec"},Json.Str{"set standard_conforming_strings = on"}])
    keys : Json.Json <- Db.ask([Json.Str{"exec"},Json.Str{Session.query()}])
    _ : Unit <- Db.lift(Unit,Session.generate(keys,root,dir ++ "/BwfSession"))
    fields : Json.Json <- catalog(needs_models(files),libs)
    lower(remaining(files,Json.Obj{cached}),layout,sources,fields,Parameters.contracts(files,sources),initial,Projections.Cache{[],[]})
  do IO<Prepared>:
    worker : Channel.Channel <- Db.open(tool,url)
    reply : Channel.Channel & Prepared <- Db.Session.run(Prepared,action,worker)
    completed(reply)

def directory(path: String) -> IO(Bool):
  import "./directory.c"

def parents(files: List<&2,S.FileInfo>, +dir: String, +base: String) -> List<&2,String>:
  match files:
    case Nil{}: []
    case S.FileInfo{path,_,_,_,_} <> rest:
      Host.parent(S.staged(dir,base,path)) <> parents(rest,dir,base)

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

def bend_urls(root: String, +path: String, +raw: String, +imports: Json.Json, forms: Json.Json, +sql_prefixed: Bool) -> IO(String):
  +routes = HtmlImports.routes(HtmlImports.fields(imports), forms, Json.Null{})
  # SQL modules were expanded before query inference. The same pass also
  # serves SQL-free modules during an incremental development rebuild.
  +code = Lex.select(String,Bool.not(sql_prefixed) && short_task(imports,root,raw),
    _ => Actions.lower(raw,raw),_ => raw)
  Lex.select(IO(String), String.ends_with(path, ".bend") && Bool.not(Forms.no_routes(routes)),
    _ => rewritten_bend(Urls.rewrite_module(code, routes), path, code, sql_prefixed),
    _ =>
      do IO<String>:
        return code)

# Keep portable package imports in Gen/. Only the isolated build may point
# to the modules specialized for this application's session key.
def emit_module(+path: String, +target: String, +code: String, +prefix: String) -> IO(Unit):
  do IO<Unit>:
    Host.write(target,"# Generated by Bwf\n" ++ code)
    Host.command("sh",["-ec",
      "mkdir -p \"$1\"; if test -f \"$2\"; then cmp -s \"$2\" \"$3\" && exit 0; " ++
      "head -n 1 \"$2\" | grep -qx '# Generated by Bwf' || { echo \"Refusing to overwrite $2\" >&2; exit 1; }; fi; " ++
      "t=$(mktemp \"$2.XXXXXXXX\"); cp \"$3\" \"$t\"; mv -f \"$t\" \"$2\"",
      "bwf-gen",Host.parent(path),path,target])
    Lex.select(IO(Unit),String.is_empty(prefix),_ => do IO<Unit>: return Unit{},_ =>
      Host.write(target,"# Generated by Bwf\n" ++ Session.specialize(code,prefix)))

def write(files: List<&2,S.FileInfo>, +layout: Layout, +lowered: Json.Json, +asset: String, +typed: Bool) -> IO(Unit):
  match files:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case S.FileInfo{+path,+source,_,_,+imports} <> rest:
      Layout{+root,dir,base,+libs,+generated,+forms} = layout
      +target = S.output(S.staged(dir,base,path))
      +parent = Host.parent(target)
      +sql_file = Json.field(lowered,path)
      +prefix = Text.choose(String,typed,Paths.relative(parent,dir ++ "/BwfSession") ++ "/","")
      do IO<Unit>:
        exists : Bool <- Host.is_file(target)
        Lex.select(IO(Unit),exists,_ => IO.die(Unit,1,"Multiple sources produce " ++ S.output(path)),_ => do IO<Unit>: return Unit{})
        +code : String <- Lex.select(IO(String),String.ends_with(path,".css"),_ => stylesheet(asset,path),_ =>
          bend_urls(root,path,
            Doc.text(Maybe.default(&2,Json.Json,sql_file,
              Maybe.default(&2,Json.Json,Json.field(generated,path),Json.Str{source}))),
            imports, forms, Maybe.is_some(&2,Json.Json,sql_file)))
        Lex.select(IO(Unit),S.module_path(path),_ =>
          do IO<Unit>:
            contents : String <- Lex.select(IO(String),String.ends_with(path,"/Gen/Db.bend"),_ =>
              do IO<String>:
                Host.read(model_file(libs)),_ => do IO<String>: return code)
            emit_module(path,target,contents,prefix),
          _ => Host.write(target,Session.specialize(String.join(S.lines(String.lines(code)),"\n"),prefix)))
        effects(Host.parent(path),parent)
        write(rest,layout,lowered,asset,typed)

def finish(state: Prepared, files: List<&2,S.FileInfo>, +layout: Layout, asset: String) -> IO(Unit):
  Prepared{sources,positions} = state
  Layout{_,dir,_,_,_,_} = layout
  do IO<Unit>:
    typed : Bool <- Host.is_file(dir ++ "/BwfSession/SessionKey.bend")
    write(files,layout,Json.Obj{sources},asset,typed)
    JsonIO.write(Json.Obj{positions})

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
    case S.FileInfo{+path,source,_,_,_} <> +rest:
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
    ready : Bool <- Host.is_file(tmp ++ "/rendered")
    rendered : Json.Json <- Lex.select(IO(Json.Json),ready,_ => JF.read(tmp ++ "/rendered"),_ => render(views,root,tmp,contracts))
    result : Doc.Fields <- catalogs(files,root,union(rendered,union(source,[])))
    bound : Bool <- Host.is_file(tmp ++ "/shared")
    shared : Json.Json <- Lex.select(IO(Json.Json),bound,_ => JF.read(tmp ++ "/shared"),_ => do IO<Json.Json>: return Json.Null{})
    return Json.Obj{("$shared",shared) <> result}

# The worker may restore a complete successful lowering before dialect
# adaptation. Its modules are relative to the stage, positions to the source.
def restored(data: Json.Json) -> IO(Prepared):
  match data:
    case Json.Arr{Json.Obj{sources} <> Json.Obj{positions} <> Nil{}}:
      do IO<Prepared>: return Prepared{sources,positions}
    case _: IO.die(Prepared,1,"Invalid development SQL snapshot")

def snapshot(result: Prepared, +tmp: String, dir: String) -> IO(Prepared):
  Prepared{+sources,+positions} = result
  do IO<Prepared>:
    requested : Bool <- Host.is_file(tmp ++ "/save-sql")
    Lex.select(IO(Unit),requested,_ =>
      do IO<Unit>:
        Host.command("cp",["-R","--",dir,tmp ++ "/sql-modules"])
        JF.write(tmp ++ "/lowered",Json.Arr{[Json.Obj{sources},Json.Obj{positions}]}),_ => do IO<Unit>: return Unit{})
    return Prepared{sources,positions}

def has_css(files: List<&2,S.FileInfo>) -> Bool:
  match files:
    case Nil{}: False{}
    case S.FileInfo{path,_,_,_,_} <> rest: String.ends_with(path,".css") || has_css(rest)

def planned(+tmp: String) -> IO(Unit):
  do IO<Unit>:
    t0 : Nat <- Profile.start()
    +input : Json.Json <- JF.read(tmp ++ "/plan")
    +root : String = Dialect.text(input,"project")
    +dir : String = Dialect.text(input,"stage")
    +base : String = Dialect.text(input,"base")
    +files : List<&2,S.FileInfo> <- S.files(Doc.items(Doc.get(input,"files")))
    +dialect : String <- Lex.select(IO(String),Doc.truth(Doc.get(input,"modern")),
      _ => Binary.path(root,"Dialect"),_ => do IO<String>: return "")
    t1 : Nat <- Profile.mark(t0,"stage_plan")
    Host.command("mkdir","-p" <> "--" <> dir <> Hash.argv(parents(files,dir,base)))
    t2 : Nat <- Profile.mark(t1,"directories")
    contracts : Bool <- Host.is_file(tmp ++ "/compile-contracts")
    # A cold checkout builds the OpenAPI tools here. The surrounding stage owns the build timeout.
    Lex.select(IO(Unit),contracts,_ => Child.run([root ++ "/scripts/bend-tool","OpenApi","--stage",root,tmp]),_ => do IO<Unit>: return Unit{})
    +generated : Json.Json <- artifacts(root,tmp,files)
    has_forms : Bool <- Host.is_file(tmp ++ "/forms")
    forms : Json.Json <- Lex.select(IO(Json.Json),has_forms,_ => JF.read(tmp ++ "/forms"),_ => do IO<Json.Json>: return Json.Null{})
    +layout : Layout = Layout{root,dir,base,S.staged(dir,base,root ++ "/libs"),generated,forms}
    t3 : Nat <- Profile.mark(t2,"views")
    reuse : Bool <- Host.is_file(tmp ++ "/lowered")
    +database : String <- Host.environment("DATABASE_URL","")
    state : Prepared <- Lex.select(IO(Prepared),reuse,_ =>
      do IO<Prepared>:
        data : Json.Json <- JF.read(tmp ++ "/lowered")
        restored(data),_ => Lex.select(IO(Prepared),Bool.not(String.is_empty(database)),_ =>
      do IO<Prepared>:
        meta : String <- Binary.path(root,"SqlMetadata")
        partial : Bool <- Host.is_file(tmp ++ "/partial")
        prior : Prepared <- Lex.select(IO(Prepared),partial,_ =>
          do IO<Prepared>:
            data : Json.Json <- JF.read(tmp ++ "/partial")
            restored(data),_ => do IO<Prepared>: return Prepared{[],[]})
        done : Prepared <- prepare(files,layout,meta,database,S.syntax(files,generated,[]),prior)
        snapshot(done,tmp,dir),_ => do IO<Prepared>: return Prepared{[],[]}))
    t4 : Nat <- Profile.mark(t3,"typed_sql")
    asset : String <- Lex.select(IO(String),has_css(files),_ => Binary.path(root,"Assets"),_ => do IO<String>: return "")
    finish(state,files,layout,asset)
    t5 : Nat <- Profile.mark(t4,"write_sources")
    Dialect.adapt(input,files,dialect)
    _ : Nat <- Profile.mark(t5,"adapt")
    return Unit{}

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "--prepared" <> tmp <> Nil{}: planned(tmp)
    case _: IO.die(Unit,1,"Expected a prepared source graph")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
