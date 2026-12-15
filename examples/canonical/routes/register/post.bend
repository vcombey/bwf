import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Sql.bend as Sql
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Auth.bend as Auth
import bend-web-framework@0.1.1.0/Form.bend as Form

import ../../Model/Account/Registration.bend as Account

def validate(context: Controller.Context, input: GenApi.RegisterInput) -> IO(GenApi.RegisterValidation(Account.BusinessError)):
  GenApi.fields_Register(~Account.BusinessError, input, Account.username, Account.email, Form.keep(~GenApi.NewPassword, ~Empty))

def conflict(row: Sql.Outcome(Maybe<&2, Sql.Id<"users">>)) -> GenApi.RegisterResult(Account.BusinessError):
  match row:
    case Done{Some{_}}: Fail{Form.Business{GenApi.RegistrationFieldUsername{}, Account.Taken{}}}
    case Done{None{}}: Fail{Form.Business{GenApi.RegistrationFieldEmail{}, Account.EmailTaken{}}}
    case Fail{_}: Done{GenApi.Register500{"Request failed"}}

def registered(result: Sql.Outcome(Maybe<&2, Sql.Id<"users">>), context: Controller.Context, username: String) -> IO(GenApi.RegisterResult(Account.BusinessError)):
  match result:
    case Fail{_}:
      do IO<GenApi.RegisterResult(Account.BusinessError)>:
        return Done{GenApi.Register500{"Request failed"}}
    case Done{Some{Sql.Id{id}}}:
      do IO<GenApi.RegisterResult(Account.BusinessError)>:
        return Done{GenApi.Register303{Contract.SignIn{context, id, GenApi.target_home(None{}, None{}, None{})}}}
    case Done{None{}}:
      do IO<GenApi.RegisterResult(Account.BusinessError)>:
        row <- sql """
          SELECT
            id
          FROM
            users
          WHERE
            username = ${username}
          LIMIT
            1
        """
        return conflict(row)

def store_account(result: Result<&1, &1, U32 & String, String>, context: Controller.Context, +username: String, email: String) -> IO(GenApi.RegisterResult(Account.BusinessError)):
  match result:
    case Fail{_}:
      do IO<GenApi.RegisterResult(Account.BusinessError)>:
        return Done{GenApi.Register500{"Request failed"}}
    case Done{hash}:
      do IO<GenApi.RegisterResult(Account.BusinessError)>:
        row <- sql """
          INSERT INTO
            users (username, email, password_hash)
          VALUES
            (${username}, ${email}, ${hash})
          ON CONFLICT DO NOTHING
          RETURNING
            id
        """
        registered(row, context, username)

def action(context: Controller.Context, account: GenApi.Registration) -> IO(GenApi.RegisterResult(Account.BusinessError)):
  GenApi.Registration{name, email, password} = account
  do IO<GenApi.RegisterResult(Account.BusinessError)>:
    hash : Result<&1, &1, U32 & String, String> <- Auth.hash(GenApi.encode_NewPassword(password))
    store_account(hash, context, GenApi.encode_AccountUsername(name), GenApi.encode_Email(email))
