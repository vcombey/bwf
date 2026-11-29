import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../../src/Bwf/Auth.bend as Auth
import ../../../../../../libs/sql/Sql.bend as Sql

def invalid_credentials() -> Api.LoginResponse:
  Api.Login401{"Invalid credentials"}

def authenticated(ok: Bool, context: Controller.Context, id: String) -> IO(Api.LoginResponse):
  match ok:
    case False{}: IO.pure(Api.LoginResponse, invalid_credentials())
    case True{}: IO.pure(Api.LoginResponse, Api.Login303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}})

def found(result: Result<&2, &2, String, Maybe<&2, Sql.Pair(String, String)>>, context: Controller.Context, password: String) -> IO(Api.LoginResponse):
  match result:
    case Fail{_}: IO.pure(Api.LoginResponse, Api.Login500{"Request failed"})
    case Done{Some{(id, hash)}}:
      do IO<Api.LoginResponse>:
        ok : Bool <- Auth.verify(password, hash)
        authenticated(ok, context, id)
    case Done{None{}}: IO.pure(Api.LoginResponse, invalid_credentials())

def action(context: Controller.Context, input: Api.Credentials) -> IO(Api.LoginResponse):
  Api.Credentials{raw, password} = input
  email = String.to_lower(String.trim(raw))
  +current = context
  do IO<Api.LoginResponse>:
    user <- sql(Controller.context_database(current)) """
      SELECT id, password_hash
      FROM users
      WHERE email = ${email}
    """
    found(user, current, password)
