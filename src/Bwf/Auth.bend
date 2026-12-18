import Base
import ./Crypto.bend as Crypto
import ./Session.bend as Session
import ./SessionKey.bend as Key
import ../../libs/http/Text.bend as Text
import ../../libs/sql/Sql.bend as Sql
import ../../libs/postgres_runtime/Postgres.bend as Pg

def hash_result(result: Result<&1, &1, U32 & String, String>, salt: String) -> Result<&1, &1, U32 & String, String>:
  match result:
    case Fail{e}: Fail{e}
    case Done{hash}: Done{"scrypt$32768$8$1$" ++ salt ++ "$" ++ hash}

def hash_with(password: String, +salt: String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    result : Result<&1, &1, U32 & String, String> <- Crypto.password_hash(password, salt)
    return hash_result(result, salt)

def hash(password: String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    salt : String <- Session.random_token(8n)
    hash_with(password, salt)

def verified(result: Result<&1, &1, U32 & String, String>, expected: String) -> IO(Bool):
  match result:
    case Fail{e}:
      do IO<Bool>:
        return False{}
    case Done{actual}: Crypto.equal(actual, expected)

def verify_parts(parts: List<&2, String>, password: String) -> IO(Bool):
  match parts:
    case version <> n <> r <> p <> salt <> expected <> Nil{}:
      Text.choose(IO(Bool), String.eq(version, "scrypt") && String.eq(n, "32768") && String.eq(r, "8") && String.eq(p, "1"),
        IO.bind(Result<&1, &1, U32 & String, String>, Bool, Crypto.password_hash(password, salt), result => verified(result, expected)), do IO<Bool>: return False{})
    case _:
      do IO<Bool>:
        return False{}

def verify(password: String, encoded: String) -> IO(Bool):
  verify_parts(String.split(encoded, '$'), password)

# Authentication rotates both identifiers, invalidating the anonymous session.
def rotated(result: Result<&1, &1, U32 & String, List<&2, Sql.Rows>>, token: Session.Token, csrf: Session.CsrfToken, user: Session.UserId) -> Result<&2, &2, String, Session.Session>:
  match result:
    case Fail{(code, message)}: Fail{message}
    case Done{_}: Done{Session.Session{token, csrf, Some{user}}}

def rotate_with(database: String, session: Session.Session, +user: Session.UserId, +token: Session.Token, +csrf: Session.CsrfToken) -> IO(Result<&2, &2, String, Session.Session>):
  Session.Session{old, old_csrf, old_user} = session
  do IO<Result<&2, &2, String, Session.Session>>:
    result : Result<&1, &1, U32 & String, List<&2, Sql.Rows>> <- Pg.transaction(database, [Pg.Statement{"delete from bwf_sessions where token=$1", [Some{Session.token_value(old)}]}, Pg.Statement{"insert into bwf_sessions(token,csrf,user_id,expires_at) values($1,$2,$3,now()+interval '1 day')", [Some{Session.token_value(token)}, Some{Session.csrf_value(csrf)}, Some{Key.encode(user)}]}])
    return rotated(result, token, csrf, user)

def login(database: String, session: Session.Session, user: Session.UserId) -> IO(Result<&2, &2, String, Session.Session>):
  do IO<Result<&2, &2, String, Session.Session>>:
    token : Session.Token <- Session.new_token()
    csrf : Session.CsrfToken <- Session.new_csrf()
    rotate_with(database, session, user, token, csrf)
