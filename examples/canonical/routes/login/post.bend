import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Auth.bend as Auth
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Sql.bend as Sql

import ../../Model/Account/Login.bend as Login
import ../../Model/Account/Validation.bend as Validation

def invalid_credentials() -> Gen.LoginResult(Login.BusinessError):
  Fail{Form.Business{Gen.CredentialsFieldPassword{}, Login.InvalidCredentials{}}}

def authenticated(ok: Bool, context: Controller.Context, user: Gen.UserId) -> Gen.LoginResult(Login.BusinessError):
  match ok:
    case False{}: invalid_credentials()
    case True{}: Done{Gen.Login303{Contract.SignIn{context, user, url("/")}}}

def verify(context: Controller.Context, password: Auth.Password,
           row: Sql.Outcome(Maybe<&2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)>)) -> IO(Gen.LoginResult(Login.BusinessError)):
  match row:
    case Fail{_}:
      do IO<Gen.LoginResult(Login.BusinessError)>:
        return Done{Gen.Login500{}}
    case Done{None{}}:
      do IO<Gen.LoginResult(Login.BusinessError)>:
        return invalid_credentials()
    case Done{Some{(id, Gen.UserPasswordHash{hash, _})}}:
      do IO<Gen.LoginResult(Login.BusinessError)>:
        ok : Bool <- Auth.verify_stored(password, Auth.decode_hash(hash))
        return authenticated(ok, context, id)

def action(context: Controller.Context, input: Gen.Credentials) -> IO(Gen.LoginResult(Login.BusinessError)):
  Gen.Credentials{address, password} = input
  email = {Gen.UserEmail{Validation.normalize_email(Gen.encode_Email(address)), Unit{}} : Gen.UserEmail}
  do IO<Gen.LoginResult(Login.BusinessError)>:
    row <- sql """
      SELECT id, password_hash FROM users WHERE email = ${email}
    """
    verify(context, Auth.Password{Gen.encode_CredentialsPassword(password)}, row)
