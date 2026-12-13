import Base
import ../Driver/Database.bend as Owner
import ../Tooling/Channel.bend as C
import ../Tooling/Checker.bend as Checker
import ../Tooling/Document.bend as Doc
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Services is Type:
  Services{db: Maybe<C.Channel>, checker: Maybe<C.Channel>}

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
        return flags(lookup,root),_ => do IO<List<&2,String>>: return [])

def checker(root: String, native: Bool, env: List<&2,String>) -> IO(Maybe<C.Channel>):
  do IO<Maybe<C.Channel>>:
    args : List<&2,String> <- Checker.arguments(root,native)
    limit : String <- Host.environment("BUN_CONFIG_MAX_HTTP_REQUESTS","8")
    worker : C.Channel <- C.spawn("env" <> ("BUN_CONFIG_MAX_HTTP_REQUESTS=" ++ limit) <> Hash.argv(List.append(&2,String,env,"bun" <> args)))
    return Some{worker}

def start(+root: String, +native: Bool, cache: Bool, env: List<&2,String>, database: Bool) -> IO(Services):
  do IO<Services>:
    db : Maybe<C.Channel> <- Lex.select(IO(Maybe<C.Channel>),database,_ =>
      do IO<Maybe<C.Channel>>:
        worker : C.Channel <- Owner.spawn_project(root)
        return Some{worker},_ => do IO<Maybe<C.Channel>>: return None{})
    verified : Maybe<C.Channel> <- Lex.select(IO(Maybe<C.Channel>),cache,_ => checker(root,native,env),_ => do IO<Maybe<C.Channel>>: return None{})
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
    Lex.select(IO(Unit),String.is_empty(err) && Bool.not(Doc.truth(Doc.get(row,"prepared"))),_ => IO.print("Bwf typecheck: " ++ state ++ " " ++ count ++ " Base/Bwf declarations; checked " ++
      number(Doc.get(row,"checked")) ++ " declarations in " ++ number(Doc.get(row,"checkMs")) ++ " ms; reused " ++ number(Doc.get(row,"application")) ++ " application declarations"),_ => do IO<Unit>: return Unit{})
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
    case (worker,SNil{}):
      do IO<C.Channel & String>:
        return (worker,Json.quote("Bend development checker disconnected"))
    case (worker,+line): logged(String.starts_with(line,"BWF-CHECK "),worker,line)

def db_reply(reply: C.Channel & String, checker: Maybe<C.Channel>) -> Services & String:
  (db,+line) = reply
  (Services{Some{db},checker},Text.choose(String,String.is_empty(line),"[\"\",\"\",\"Build database supervisor disconnected\"]",String.trim_end(line)))

def checked_reply(reply: C.Channel & String, db: Maybe<C.Channel>) -> Services & String:
  (worker,line) = reply
  (Services{db,Some{worker}},line)

def compile(checker: Maybe<C.Channel>, db: Maybe<C.Channel>, query: Json.Json) -> IO(Services & String):
  match checker:
    case None{}:
      do IO<Services & String>:
        return (Services{db,None{}},Json.quote("The development checker is unavailable"))
    case Some{worker}:
      do IO<Services & String>:
        value : String <- IO.pass(String,JsonIO.scalar_text(Json.render(query)))
        result : C.Channel & String <- C.exchange(worker,value)
        reply : C.Channel & String <- check_result(result)
        return checked_reply(reply,db)

def request(query: Json.Json, service: Services) -> IO(Services & String):
  match query service:
    case Json.Str{"database"} Services{Some{db},checker}:
      do IO<Services & String>:
        reply : C.Channel & String <- C.exchange(db,"connect")
        return db_reply(reply,checker)
    case Json.Str{"database"} Services{None{},checker}:
      do IO<Services & String>:
        return (Services{None{},checker},"[\"\",\"\",\"TypedSQL requires PostgreSQL. Restart bwf dev with BWF_DEV_DATABASE=1.\"]")
    case _ Services{db,checker}: compile(checker,db,query)

def close_channel(channel: Maybe<C.Channel>) -> IO(Unit):
  match channel:
    case None{}:
      do IO<Unit>:
        return Unit{}
    case Some{c}: C.close(c)

def close(services: Services) -> IO(Unit):
  Services{db,checker} = services
  do IO<Unit>:
    close_channel(checker)
    close_channel(db)
