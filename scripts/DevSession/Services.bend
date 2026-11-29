import Base
import ../Driver/Database.bend as Owner
import ../Tooling/Binary.bend as Binary
import ../Tooling/Channel.bend as C
import ../Tooling/Document.bend as Doc
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/Project.bend as Project
import ../Tooling/JsonFile.bend as JF
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Services is Type:
  Services{db: C.Channel, checker: Maybe<C.Channel>}

def flags(lookup: U32 & (String & String), root: String) -> List<&2,String>:
  match lookup:
    case (0,(path,_)): ["CC=" ++ root ++ "/scripts/dev-cc","BWF_DEV_CLANG=" ++ String.trim_end(path)]
    case _: []

def cc(+root: String, native: Bool) -> IO(List<&2,String>):
  do IO<List<&2,String>>:
    external : String <- Host.environment("CC","")
    Lex.select(IO(List<&2,String>),native && String.is_empty(external),_ =>
      do IO<List<&2,String>>:
        lookup : U32 & (String & String) <- IO.try(U32 & (String & String),Process.run("sh",["-c","command -v clang"],"",4096,10000))
        return flags(lookup,root),_ => IO.pure(List<&2,String>,[]))

def checker(+root: String, +native: Bool, env: List<&2,String>) -> IO(Maybe<C.Channel>):
  +installed = root ++ "/.bwf/toolchains/2.0.40/bin/bend"
  do IO<Maybe<C.Channel>>:
    +dialect : String <- Binary.path(root,"Dialect")
    compiler : String <- Lex.select(IO(String),native,_ => IO.pure(String,installed),_ => Host.run(dialect,["bun-base",installed,"2.0.40"]))
    sources : String <- Host.run(dialect,["checker",String.trim_end(compiler),root ++ "/scripts/bend-dev-checker.patch","2.0.40"])
    worker : C.Channel <- C.spawn("env" <> Hash.argv(List.append(&2,String,env,["bun",root ++ "/scripts/checker_worker.ts",String.trim_end(sources)])))
    return Some{worker}

def start(+root: String, +native: Bool, cache: Bool, env: List<&2,String>) -> IO(Services):
  do IO<Services>:
    migrations : String <- Project.migrations(root)
    config : Owner.Config <- Owner.config(root,migrations)
    db : C.Channel <- Owner.spawn(config)
    verified : Maybe<C.Channel> <- Lex.select(IO(Maybe<C.Channel>),cache,_ => checker(root,native,env),_ => IO.pure(Maybe<C.Channel>,None{}))
    return Services{db,verified}

def number(value: Json.Json) -> String:
  match value:
    case Json.Number{s}: s
    case _: "0"

def checked(+row: Json.Json) -> IO(String):
  +err = Doc.text(Doc.get(row,"error"))
  +count = number(Doc.get(row,"framework"))
  state = Text.choose(String,String.eq(count,"0"),"uncached",Text.choose(String,Doc.truth(Doc.get(row,"hit")),"reused","primed"))
  do IO<String>:
    Lex.select(IO(Unit),String.is_empty(err),_ => IO.print("Bwf typecheck: " ++ state ++ " " ++ count ++ " Base/Bwf declarations; checked " ++
      number(Doc.get(row,"checked")) ++ " declarations in " ++ number(Doc.get(row,"checkMs")) ++ " ms"),_ => IO.pure(Unit,Unit{}))
    return Json.quote(err)

@unsafe
def logged(answer: Bool, worker: C.Channel, line: String) -> IO(C.Channel & String):
  match answer:
    case True{}:
      do IO<C.Channel & String>:
        row : Json.Json <- JF.parsed(Json.parse(String.drop(line,10n)))
        response : String <- checked(row)
        return (worker,response)
    case False{}:
      do IO<C.Channel & String>:
        IO.write(line)
        more : C.Channel & String <- C.read(worker)
        check_result(more)

@unsafe
def check_result(reply: C.Channel & String) -> IO(C.Channel & String):
  match reply:
    case (worker,SNil{}): IO.pure(C.Channel & String,(worker,Json.quote("Bend development checker disconnected")))
    case (worker,+line): logged(String.starts_with(line,"BWF-CHECK "),worker,line)

def db_reply(reply: C.Channel & String, checker: Maybe<C.Channel>) -> Services & String:
  (db,+line) = reply
  (Services{db,checker},Text.choose(String,String.is_empty(line),"[\"\",\"\",\"Build database supervisor disconnected\"]",String.trim_end(line)))

def checked_reply(reply: C.Channel & String, db: C.Channel) -> Services & String:
  (worker,line) = reply
  (Services{db,Some{worker}},line)

def compile(checker: Maybe<C.Channel>, db: C.Channel, query: Json.Json) -> IO(Services & String):
  match checker:
    case None{}: IO.pure(Services & String,(Services{db,None{}},Json.quote("The development checker is unavailable")))
    case Some{worker}:
      do IO<Services & String>:
        value : String <- IO.pass(String,JsonIO.scalar_text(Json.render(query)))
        result : C.Channel & String <- C.exchange(worker,value)
        reply : C.Channel & String <- check_result(result)
        return checked_reply(reply,db)

def request(query: Json.Json, service: Services) -> IO(Services & String):
  match query service:
    case Json.Str{"database"} Services{db,checker}:
      do IO<Services & String>:
        reply : C.Channel & String <- C.exchange(db,"connect")
        return db_reply(reply,checker)
    case _ Services{db,checker}: compile(checker,db,query)

def close_check(checker: Maybe<C.Channel>) -> IO(Unit):
  match checker:
    case None{}: IO.pure(Unit,Unit{})
    case Some{c}: C.close(c)

def close(services: Services) -> IO(Unit):
  Services{db,checker} = services
  do IO<Unit>:
    close_check(checker)
    C.close(db)
