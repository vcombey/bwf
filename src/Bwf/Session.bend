import Base
import ../../libs/sql/Sql.bend as Sql
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http
import ./Cookie.bend as Cookie

type Session is Data:
  Session{token: String, csrf: String, user: Maybe<&2, String>}

# Eight independently sampled words; separators make the encoding injective.
def random_token(fuel: Nat) -> IO(String):
  match fuel:
    case 0n: IO.pure(String, "")
    case 1n+n:
      do IO<String>:
        word : U32 <- IO.try(U32, IO.random_u32())
        rest : String <- random_token(n)
        return U32.show(word) ++ "." ++ rest

def stored(result: Result<&2, &2, String, Sql.Rows>, token: String, csrf: String) -> Result<&2, &2, String, Session>:
  match result:
    case Fail{error}: Fail{error}
    case Done{_}: Done{Session{token, csrf, None{}}}

def create_with(database: String, +token: String, +csrf: String) -> IO(Result<&2, &2, String, Session>):
  do IO<Result<&2, &2, String, Session>>:
    result : Result<&2, &2, String, Sql.Rows> <- Sql.query(database, "insert into bwf_sessions (token, csrf, expires_at) values ($1,$2,now()+interval '1 day')", [Some{token}, Some{csrf}])
    return stored(result, token, csrf)

def create(database: String) -> IO(Result<&2, &2, String, Session>):
  do IO<Result<&2, &2, String, Session>>:
    token : String <- random_token(8n)
    csrf : String <- random_token(8n)
    create_with(database, token, csrf)

def loaded(result: Result<&2, &2, String, Sql.Rows>) -> Result<&2, &2, String, Maybe<&2, Session>>:
  match result:
    case Fail{e}: Fail{e}
    case Done{Nil{}}: Done{None{}}
    case Done{[ [Some{token}, Some{csrf}, user] ]}: Done{Some{Session{token, csrf, user}}}
    case Done{_}: Fail{"Invalid session row"}

def load(database: String, request: Http.Request) -> IO(Result<&2, &2, String, Maybe<&2, Session>>):
  do IO<Result<&2, &2, String, Maybe<&2, Session>>>:
    rows : Result<&2, &2, String, Sql.Rows> <- Sql.query(database, "select token, csrf, user_id from bwf_sessions where token=$1 and expires_at>now()", [Cookie.get(request, "bwf_session")])
    return loaded(rows)

def cookie(session: Session, secure: Bool, response: Http.Response) -> Http.Response:
  Session{token, csrf, user} = session
  Cookie.set("bwf_session", token, secure, 86400, response)

def csrf_token(session: Session) -> String:
  Session{token, csrf, user} = session
  csrf

def user_id(session: Session) -> Maybe<&2, String>:
  Session{token, csrf, user} = session
  user

def destroy(database: String, session: Session) -> IO(Result<&2, &2, String, Sql.Rows>):
  Session{token, csrf, user} = session
  Sql.query(database, "delete from bwf_sessions where token=$1", [Some{token}])
