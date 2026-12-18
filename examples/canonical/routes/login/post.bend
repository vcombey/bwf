import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Auth.bend as Auth
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Sql.bend as Sql

import ../../Model/Account/Validation.bend as Validation

def invalid_credentials() -> Gen.LoginResponse:
  Gen.Login401{"Invalid credentials"}

def authenticated(ok: Bool, context: Controller.Context, user: Gen.UserId) -> Gen.LoginResponse:
  match ok:
    case False{}: invalid_credentials()
    case True{}:
      Gen.Login303{Contract.SignIn{context, user, url("/")}}

def verify(context: Controller.Context, password: String, user: Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)) -> Action.Task<Gen.LoginResponse, Gen.LoginResponse>:
  (id, Gen.UserPasswordHash{hash, _}) = user
  -R = Gen.LoginResponse
  Action.Task{do IO<Result<&1, &1, R, R>>:
    ok : Bool <- Auth.verify_stored(Auth.Password{password}, Auth.decode_hash(hash))
    return Done{authenticated(ok, context, id)}}

def action(context: Controller.Context, input: Gen.Credentials) -> Action.Task<Gen.LoginResponse>:
  Gen.Credentials{address, password} = input
  email = {Gen.UserEmail{Validation.normalize_email(Gen.encode_Email(address)), Unit{}} : Gen.UserEmail}
  -R = Gen.LoginResponse
  -User = Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)
  do Action.Task:
    user : User <- Action.require(R, User, sql """
      SELECT id, password_hash FROM users WHERE email = ${email}
    """, invalid_credentials(), Gen.Login500{})
    verify(context, Gen.encode_CredentialsPassword(password), user)
