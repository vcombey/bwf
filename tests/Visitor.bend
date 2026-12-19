import Base
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Session.bend as Session
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import ./fixtures/visitor.openapi.yaml as Api

def remove(visitor: Contract.Visitor) -> IO(Api.RemoveResponse):
  do IO<Api.RemoveResponse>:
    return Api.Remove204{}

def write(config: Controller.Config, headers: List<&2,Text.Field>) -> IO(Controller.Response):
  Api.run_remove(remove, config, Unit{}, Http.Request{"DELETE", "/", [], headers, ""})

def status(response: Controller.Response) -> U32:
  match response:
    case Controller.Raw{Http.Response{code,_,_}}: code
    case _: 0

def destroyed(result: Sql.Outcome(Sql.Rows)) -> IO(Unit):
  match result:
    case Fail{error}: IO.die(Unit,1,error)
    case Done{_}: do IO<Unit>: return Unit{}

def visitor_writes(+database: String, result: Sql.Outcome(Session.Session)) -> IO(Unit):
  match result:
    case Fail{error}: IO.die(Unit,1,error)
    case Done{+session}:
      Session.Session{token,_,_} = session
      +cookie = {Text.Field{"cookie","bwf_session=" ++ Session.token_value(token)} : Text.Field}
      +config = {Controller.Config{database,"/login",False{}} : Controller.Config}
      do IO<Unit>:
        guest : Controller.Response <- write(config,[])
        denied : Controller.Response <- write(config,[cookie])
        accepted : Controller.Response <- write(config,[cookie,Text.Field{"x-csrf-token",Session.csrf_token(session)}])
        result : Sql.Outcome(Sql.Rows) <- Session.destroy(database,session)
        destroyed(result)
        Text.choose(IO(Unit),U32.is_eq(status(guest),204) && U32.is_eq(status(denied),403) && U32.is_eq(status(accepted),204),
          IO.print("PASS optional cookie authentication checks CSRF on writes"),IO.die(Unit,1,"Unexpected optional session CSRF result"))

def main() -> IO(Unit):
  do IO<Unit>:
    +database : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    session : Sql.Outcome(Session.Session) <- Session.create(database)
    visitor_writes(database,session)
