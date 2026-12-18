import Base
import ../../libs/sql/Sql.bend as Sql
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http
import ./Cookie.bend as Cookie
import ./SessionKey.bend as Key

def UserId() -> Data:
  Key.Id

type Session is Data:
  Session{token: String, csrf: String, user: Maybe<&2, UserId>}

# Eight independently sampled words; separators make the encoding injective.
def random_token(fuel: Nat) -> IO(String):
  match fuel:
    case 0n:
      do IO<String>:
        return ""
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
    case Done{[[Some{token}, Some{csrf}, None{}]]}: Done{Some{Session{token, csrf, None{}}}}
    case Done{[[Some{token}, Some{csrf}, Some{user}]]}:
      do Result<&2, &2, String, Maybe<&2, Session>>:
        id : UserId <- Key.decode(user)
        return Some{Session{token, csrf, Some{id}}}
    case Done{_}: Fail{"Invalid session row"}

def load_token(database: String, token: Maybe<&2, String>) -> IO(Result<&2, &2, String, Maybe<&2, Session>>):
  match token:
    case None{}:
      do IO<Result<&2, &2, String, Maybe<&2, Session>>>:
        return Done{None{}}
    case Some{id}:
      do IO<Result<&2, &2, String, Maybe<&2, Session>>>:
        rows : Result<&2, &2, String, Sql.Rows> <- Sql.query(database, "select token, csrf, user_id from bwf_sessions where token=$1 and expires_at>now()", [Some{id}])
        return loaded(rows)

def load(database: String, request: Http.Request) -> IO(Result<&2, &2, String, Maybe<&2, Session>>):
  load_token(database, Cookie.get(request, "bwf_session"))

def cookie_header(session: Session, secure: Bool) -> Text.Field:
  Session{token, csrf, user} = session
  Cookie.header("bwf_session", token, secure, 86400)

def cookie(session: Session, secure: Bool, response: Http.Response) -> Http.Response:
  Http.with_headers([cookie_header(session, secure)], response)

def is_session_cookie(field: Text.Field) -> Bool:
  Text.Field{name, value} = field
  String.eq(String.to_lower(name), "set-cookie") && String.starts_with(value, "bwf_session=")

def cookie_if_missing(session: Session, secure: Bool, +response: Http.Response) -> Http.Response:
  Http.Response{status, headers, body} = response
  Text.choose(Http.Response, List.any(~&2, ~Text.Field, ~is_session_cookie, headers), response, cookie(session, secure, response))

def expired_cookie_header(secure: Bool) -> Text.Field:
  Cookie.header("bwf_session", "", secure, 0)

def clear_cookie(secure: Bool, response: Http.Response) -> Http.Response:
  Http.with_headers([expired_cookie_header(secure)], response)

def csrf_token(session: Session) -> String:
  Session{token, csrf, user} = session
  csrf

def user_id(session: Session) -> Maybe<&2, UserId>:
  Session{token, csrf, user} = session
  user

def destroy(database: String, session: Session) -> IO(Result<&2, &2, String, Sql.Rows>):
  Session{token, csrf, user} = session
  Sql.query(database, "delete from bwf_sessions where token=$1", [Some{token}])
