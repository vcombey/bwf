import Base
import ../../../Model/Account/Validation.bend as Validation
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Auth as Auth
import Bwf.Sql as Sql

def invalid_credentials() -> Api.LoginResponse:
  Api.Login401{"Invalid credentials"}

def authenticated(ok: Bool, context: Controller.Context, user: Sql.Id<"users">) -> IO(Api.LoginResponse):
  match ok:
    case False{}:
      do IO<Api.LoginResponse>:
        return invalid_credentials()
    case True{}:
      Sql.Id{id} = user
      do IO<Api.LoginResponse>:
        return Api.Login303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}}

def found(result: Result<&2, &2, String, Maybe<&2, Sql.Pair(Sql.Id<"users">, String)>>, context: Controller.Context, password: String) -> IO(Api.LoginResponse):
  match result:
    case Fail{_}:
      do IO<Api.LoginResponse>:
        return Api.Login500{"Request failed"}
    case Done{Some{(id, hash)}}:
      do IO<Api.LoginResponse>:
        ok : Bool <- Auth.verify(password, hash)
        authenticated(ok, context, id)
    case Done{None{}}:
      do IO<Api.LoginResponse>:
        return invalid_credentials()

def action(context: Controller.Context, input: Api.Credentials) -> IO(Api.LoginResponse):
  Api.Credentials{raw, password} = input
  email = Validation.normalize_email(raw)
  +current = context
  do IO<Api.LoginResponse>:
    user <- sql(Controller.context_database(current)) """
      SELECT id, password_hash
      FROM users
      WHERE email = ${email}
    """
    found(user, current, password)
