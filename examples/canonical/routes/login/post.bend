import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Action.bend as Action
import bend-web-framework@0.1.0.0/Auth.bend as Auth
import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Sql.bend as Sql

import ../../Model/Account/Validation.bend as Validation

def invalid_credentials() -> GenApi.LoginResponse:
  GenApi.Login401{"Invalid credentials"}

def authenticated(ok: Bool, context: Controller.Context, user: Sql.Id<"users">) -> GenApi.LoginResponse:
  match ok:
    case False{}: invalid_credentials()
    case True{}:
      Sql.Id{id} = user
      GenApi.Login303{Contract.SignIn{context, id, GenApi.target_home(None{}, None{}, None{})}}

def verify(context: Controller.Context, password: String, user: Sql.BwfRowPair(Sql.Id<"users">, String)) -> Action.Task<GenApi.LoginResponse, GenApi.LoginResponse>:
  (id, hash) = user
  -R = GenApi.LoginResponse
  Action.Task{do IO<Result<&1, &1, R, R>>:
    ok : Bool <- Auth.verify(password, hash)
    return Done{authenticated(ok, context, id)}}

def action(context: Controller.Context, input: GenApi.Credentials) -> IO(GenApi.LoginResponse):
  GenApi.Credentials{address, password} = input
  email = Validation.normalize_email(GenApi.encode_Email(address))
  -R = GenApi.LoginResponse
  -User = Sql.BwfRowPair(Sql.Id<"users">, String)
  attempt = GenApi.attempt_Login(Maybe<&2, User>)
  Action.run(R, do Action.Task<R, R>:
    row : Maybe<&2, User> <- attempt(sql """
      SELECT id, password_hash
      FROM users
      WHERE email = ${email}
    """)
    user : User <- Action.found(R, User, row, invalid_credentials())
    verify(context, GenApi.encode_CredentialsPassword(password), user))
