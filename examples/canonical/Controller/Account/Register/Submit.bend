import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import Bwf.Auth as Auth
import ../../../Model/Account/Validation.bend as Validation

def registered(result: Sql.Outcome(Maybe<&2, Sql.Id<"users">>), context: Controller.Context) -> IO(Api.RegisterResponse):
  match result:
    case Fail{_}:
      do IO<Api.RegisterResponse>:
        return Api.Register500{"Request failed"}
    case Done{Some{Sql.Id{id}}}:
      do IO<Api.RegisterResponse>:
        return Api.Register303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}}
    case Done{None{}}:
      do IO<Api.RegisterResponse>:
        return Api.Register409{"Username or email is already in use"}

def store_account(result: Result<&1, &1, U32 & String, String>, +context: Controller.Context, username: String, email: String) -> IO(Api.RegisterResponse):
  match result:
    case Fail{_}:
      do IO<Api.RegisterResponse>:
        return Api.Register500{"Request failed"}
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
    case False{}:
      do IO<Api.RegisterResponse>:
        return Api.Register422{"Enter a username, valid email, and password of 8 to 256 characters"}
    case True{}:
      do IO<Api.RegisterResponse>:
        hash : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        store_account(hash, context, username, email)

def action(context: Controller.Context, input: Api.Registration) -> IO(Api.RegisterResponse):
  Api.Registration{name, address, +password} = input
  +username = String.trim(name)
  +email = Validation.normalize_email(address)
  register_valid(Validation.valid_username(username) && Validation.valid_email(email) && Validation.valid_password(password), context, username, email, password)
