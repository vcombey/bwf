import Base
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Auth.bend as Auth
import ../../../../../libs/sql/Sql.bend as Sql
import ./Authentication.bend as Authentication

def invalid_credentials() -> Controller.Response:
  Controller.text(401, "Invalid credentials")

def authenticated(ok: Bool, context: Controller.Context, id: String) -> IO(Controller.Response):
  match ok:
    case False{}: IO.pure(Controller.Response, invalid_credentials())
    case True{}: Authentication.connect(context, id)

def found(result: Result<&2, &2, String, Maybe<&2, Sql.Pair(String, String)>>, context: Controller.Context, password: String) -> IO(Controller.Response):
  match result:
    case Fail{_}: IO.pure(Controller.Response, Controller.server_error())
    case Done{Some{(id, hash)}}:
      do IO<Controller.Response>:
        ok : Bool <- Auth.verify(password, hash)
        authenticated(ok, context, id)
    case Done{None{}}: IO.pure(Controller.Response, invalid_credentials())

def action(context: Controller.Context, params: Unit, input: Authentication.Credentials) -> IO(Controller.Response):
  Authentication.Credentials{email, password} = input
  +current = context
  do IO<Controller.Response>:
    user <- sql(Controller.context_database(current)) """
      SELECT id, password_hash
      FROM users
      WHERE email = ${email}
    """
    found(user, current, password)
