import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Auth.bend as Auth
import bend-web-framework@0.1.0.0/Sql.bend as Sql

import ../../Model/Account/Validation.bend as Validation

def invalid_credentials() -> GenApi.LoginResponse:
  GenApi.Login401{"Invalid credentials"}

def authenticated(ok: Bool, context: Controller.Context, user: Sql.Id<"users">) -> IO(GenApi.LoginResponse):
  match ok:
    case False{}:
      do IO<GenApi.LoginResponse>:
        return invalid_credentials()
    case True{}:
      Sql.Id{id} = user
      do IO<GenApi.LoginResponse>:
        return GenApi.Login303{Contract.SignIn{context, id, GenApi.target_home(None{}, None{}, None{})}}

def found(result: Result<&2, &2, String, Maybe<&2, Sql.BwfRowPair(Sql.Id<"users">, String)>>, context: Controller.Context, password: String) -> IO(GenApi.LoginResponse):
  match result:
    case Fail{_}:
      do IO<GenApi.LoginResponse>:
        return GenApi.Login500{"Request failed"}
    case Done{Some{(id, hash)}}:
      do IO<GenApi.LoginResponse>:
        ok : Bool <- Auth.verify(password, hash)
        authenticated(ok, context, id)
    case Done{None{}}:
      do IO<GenApi.LoginResponse>:
        return invalid_credentials()

def action(context: Controller.Context, input: GenApi.Credentials) -> IO(GenApi.LoginResponse):
  GenApi.Credentials{raw, password} = input
  email = Validation.normalize_email(raw)
  do IO<GenApi.LoginResponse>:
    user <- sql """
      SELECT id, password_hash
      FROM users
      WHERE email = ${email}
    """
    found(user, context, password)
