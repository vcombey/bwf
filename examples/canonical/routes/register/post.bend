import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Auth.bend as Auth
import bend-web-framework@0.1.2.0/Form.bend as Form

import ../../Model/Account/Registration.bend as Account

def validate(context: Controller.Context, input: Gen.RegisterInput) -> IO(Gen.RegisterValidation(Account.BusinessError)):
  Gen.fields_Register(~Account.BusinessError, input, Account.username, Account.email, Form.keep(~Gen.NewPassword, ~Empty))

def conflict(row: Sql.Outcome(Maybe<&2, Gen.UserId>)) -> Gen.RegisterResult(Account.BusinessError):
  match row:
    case Done{Some{_}}: Fail{Form.Business{Gen.RegistrationFieldUsername{}, Account.Taken{}}}
    case Done{None{}}: Fail{Form.Business{Gen.RegistrationFieldEmail{}, Account.EmailTaken{}}}
    case Fail{_}: Done{Gen.Register500{}}

def registered(result: Sql.Outcome(Maybe<&2, Gen.UserId>), context: Controller.Context, username: Gen.AccountUsername) -> IO(Gen.RegisterResult(Account.BusinessError)):
  match result:
    case Fail{_}:
      do IO<Gen.RegisterResult(Account.BusinessError)>:
        return Done{Gen.Register500{}}
    case Done{Some{id}}:
      do IO<Gen.RegisterResult(Account.BusinessError)>:
        return Done{Gen.Register303{Contract.SignIn{context, id, url("/")}}}
    case Done{None{}}:
      do IO<Gen.RegisterResult(Account.BusinessError)>:
        row <- sql """
          SELECT id FROM users WHERE username = ${username} LIMIT 1
        """
        return conflict(row)

def store_account(result: Result<&1, &1, U32 & String, Auth.PasswordHash>, context: Controller.Context, +username: Gen.AccountUsername, email: Gen.Email) -> IO(Gen.RegisterResult(Account.BusinessError)):
  match result:
    case Fail{_}:
      do IO<Gen.RegisterResult(Account.BusinessError)>:
        return Done{Gen.Register500{}}
    case Done{digest}:
      hash = {Gen.UserPasswordHash{Auth.encoded(digest), Unit{}} : Gen.UserPasswordHash}
      do IO<Gen.RegisterResult(Account.BusinessError)>:
        row <- sql """
          INSERT INTO users (username, email, password_hash)
          VALUES (${username}, ${email}, ${hash})
          ON CONFLICT DO NOTHING
          RETURNING id
        """
        registered(row, context, username)

def action(context: Controller.Context, account: Gen.Registration) -> IO(Gen.RegisterResult(Account.BusinessError)):
  Gen.Registration{name, email, password} = account
  do IO<Gen.RegisterResult(Account.BusinessError)>:
    hash : Result<&1, &1, U32 & String, Auth.PasswordHash> <- Auth.hash_password(Auth.Password{Gen.encode_NewPassword(password)})
    store_account(hash, context, name, email)
