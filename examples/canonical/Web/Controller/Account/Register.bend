import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Auth.bend as Auth

def valid_username(+username: String) -> Bool:
  Api.valid_Username(username) && Nat.is_le(String.length(username), 64n)

def valid_email(+email: String) -> Bool:
  String.contains(email, "@") && Nat.is_le(String.length(email), 254n)

def valid_password(+password: String) -> Bool:
  Nat.is_ge(String.length(password), 8n) && Nat.is_le(String.length(password), 256n)

def registered(result: Sql.Outcome(Maybe<&2, String>), context: Controller.Context) -> IO(Api.RegisterResponse):
  match result:
    case Fail{_}: IO.pure(Api.RegisterResponse, Api.Register500{"Request failed"})
    case Done{Some{id}}: IO.pure(Api.RegisterResponse, Api.Register303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}})
    case Done{None{}}: IO.pure(Api.RegisterResponse, Api.Register409{"Username or email is already in use"})

def store_account(result: Result<&1, &1, U32 & String, String>, +context: Controller.Context, username: String, email: String) -> IO(Api.RegisterResponse):
  match result:
    case Fail{_}: IO.pure(Api.RegisterResponse, Api.Register500{"Request failed"})
    case Done{hash}:
      do IO<Api.RegisterResponse>:
        row <- sql """
          INSERT INTO users (username, email, password_hash)
          VALUES (${username}, ${email}, ${hash})
          ON CONFLICT DO NOTHING RETURNING id
        """
        registered(row, context)

def register_valid(valid: Bool, context: Controller.Context, username: String, email: String, password: String) -> IO(Api.RegisterResponse):
  match valid:
    case False{}: IO.pure(Api.RegisterResponse, Api.Register422{"Enter a username, valid email, and password of 8 to 256 characters"})
    case True{}:
      do IO<Api.RegisterResponse>:
        hash : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        store_account(hash, context, username, email)

def action(context: Controller.Context, input: Api.Registration) -> IO(Api.RegisterResponse):
  Api.Registration{name, address, +password} = input
  +username = String.trim(name)
  +email = String.to_lower(String.trim(address))
  register_valid(valid_username(username) && valid_email(email) && valid_password(password), context, username, email, password)
