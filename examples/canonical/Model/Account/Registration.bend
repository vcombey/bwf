import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ./Validation.bend as Validation

type UsernameError is Data:
  InvalidName{}
  Taken{}
  CannotCheck{}

type EmailError is Data:
  InvalidEmail{}
  EmailTaken{}

def BusinessError(field: GenApi.RegistrationField) -> Data:
  match field:
    case GenApi.RegistrationFieldUsername{}: UsernameError
    case GenApi.RegistrationFieldEmail{}: EmailError
    case GenApi.RegistrationFieldPassword{}: Empty

def NameResult() -> Data:
  Result<&2, &2, UsernameError, GenApi.AccountUsername>

def availability(row: Sql.Outcome(Maybe<&2, Sql.Id<"users">>), name: GenApi.AccountUsername) -> NameResult:
  match row:
    case Done{None{}}: Done{name}
    case Done{Some{_}}: Fail{Taken{}}
    case Fail{_}: Fail{CannotCheck{}}

def check_available(+name: GenApi.AccountUsername) -> IO(NameResult):
  do IO<NameResult>:
    row <- sql """
      SELECT
        id
      FROM
        users
      WHERE
        username = ${name}
      LIMIT
        1
    """
    return availability(row, name)

def available(result: Result<&2, &2, String, GenApi.AccountUsername>) -> IO(NameResult):
  match result:
    case Fail{_}:
      do IO<NameResult>:
        return Fail{InvalidName{}}
    case Done{name}:
      check_available(name)

def username(value: GenApi.AccountUsername) -> IO(NameResult):
  available(Validation.username(value))

def email_result(result: Result<&2, &2, String, GenApi.Email>) -> Result<&2, &2, EmailError, GenApi.Email>:
  match result:
    case Fail{_}: Fail{InvalidEmail{}}
    case Done{address}: Done{address}

def email(value: GenApi.Email) -> IO(Result<&2, &2, EmailError, GenApi.Email>):
  do IO<Result<&2, &2, EmailError, GenApi.Email>>:
    return email_result(Validation.email(value))
