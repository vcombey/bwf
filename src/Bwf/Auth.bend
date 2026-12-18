import Base
import ./Crypto.bend as Crypto
import ./Session.bend as Session
import ./SessionKey.bend as Key
import ../../libs/http/Text.bend as Text
import ../../libs/sql/Sql.bend as Sql
import ../../libs/postgres_runtime/Postgres.bend as Pg
import ../../libs/openapi/Url.bend as Url

type Password is Data:
  Password{secret: String}

def valid_hash(+salt: String, +digest: String) -> Bool:
  Nat.is_ge(String.length(salt), 16n) && Nat.is_le(String.length(salt), 256n) &&
    Bool.not(String.contains(salt, "$")) && Nat.is_eq(String.length(digest), 128n) && Sql.hex_pairs(digest)

type PasswordHash is Data:
  PasswordHash{salt: String, digest: String, -proof: Url.Proof(valid_hash(salt, digest))}

def encoded(value: PasswordHash) -> String:
  PasswordHash{salt, digest, _} = value
  "scrypt$32768$8$1$" ++ salt ++ "$" ++ digest

def checked_hash(salt: String, digest: String, proof: Maybe<&2, Url.Proof(valid_hash(salt, digest))>) -> Maybe<&2, PasswordHash>:
  match proof:
    case None{}: None{}
    case Some{p}: Some{PasswordHash{salt, digest, p}}

def make_hash(+salt: String, +digest: String) -> Maybe<&2, PasswordHash>:
  checked_hash(salt, digest, Url.witness(valid_hash(salt, digest)))

def parse_hash(parts: List<&2, String>) -> Maybe<&2, PasswordHash>:
  match parts:
    case [version, n, r, p, salt, digest]:
      Text.choose(Maybe<&2, PasswordHash>, String.eq(version, "scrypt") && String.eq(n, "32768") && String.eq(r, "8") && String.eq(p, "1"),
        make_hash(salt, digest), None{})
    case _: None{}

def decode_hash(value: String) -> Maybe<&2, PasswordHash>:
  parse_hash(String.split(value, '$'))

def required_hash(value: Maybe<&2, PasswordHash>) -> Result<&1, &1, U32 & String, PasswordHash>:
  match value:
    case None{}: Fail{(1, "Invalid scrypt result")}
    case Some{hash}: Done{hash}

def hash_result(result: Result<&1, &1, U32 & String, String>, salt: String) -> Result<&1, &1, U32 & String, PasswordHash>:
  match result:
    case Fail{e}: Fail{e}
    case Done{digest}: required_hash(make_hash(salt, digest))

def hash_password(password: Password) -> IO(Result<&1, &1, U32 & String, PasswordHash>):
  Password{secret} = password
  do IO<Result<&1, &1, U32 & String, PasswordHash>>:
    +salt : String <- Session.random_token(8n)
    result : Result<&1, &1, U32 & String, String> <- Crypto.password_hash(secret, salt)
    return hash_result(result, salt)

def encode_result(result: Result<&1, &1, U32 & String, PasswordHash>) -> Result<&1, &1, U32 & String, String>:
  match result:
    case Fail{e}: Fail{e}
    case Done{hash}: Done{encoded(hash)}

def hash(password: String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    result : Result<&1, &1, U32 & String, PasswordHash> <- hash_password(Password{password})
    return encode_result(result)

def verified(result: Result<&1, &1, U32 & String, String>, expected: String) -> IO(Bool):
  match result:
    case Fail{e}:
      do IO<Bool>:
        return False{}
    case Done{actual}: Crypto.equal(actual, expected)

def verify_password(password: Password, hash: PasswordHash) -> IO(Bool):
  Password{secret} = password
  PasswordHash{salt, expected, _} = hash
  do IO<Bool>:
    result : Result<&1, &1, U32 & String, String> <- Crypto.password_hash(secret, salt)
    verified(result, expected)

def verify_stored(password: Password, hash: Maybe<&2, PasswordHash>) -> IO(Bool):
  match hash:
    case Some{value}: verify_password(password, value)
    case None{}: do IO<Bool>: return False{}

def verify(password: String, value: String) -> IO(Bool):
  verify_stored(Password{password}, decode_hash(value))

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
