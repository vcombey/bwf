import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Sql.bend as Sql

import ./Validation.bend as Validation

type UsernameError is Data:
  InvalidName{}
  Taken{}
  CannotCheck{}

type EmailError is Data:
  InvalidEmail{}
  EmailTaken{}

def BusinessError(field: Gen.RegistrationField) -> Data:
  match field:
    case Gen.RegistrationFieldUsername{}: UsernameError
    case Gen.RegistrationFieldEmail{}: EmailError
    case Gen.RegistrationFieldPassword{}: Empty

def NameResult() -> Data:
  Result<&2, &2, UsernameError, Gen.AccountUsername>

def availability(row: Sql.Outcome(Maybe<&2, Gen.UserId>), name: Gen.AccountUsername) -> NameResult:
  match row:
    case Done{None{}}: Done{name}
    case Done{Some{_}}: Fail{Taken{}}
    case Fail{_}: Fail{CannotCheck{}}

def check_available(+name: Gen.AccountUsername) -> IO(NameResult):
  do IO<NameResult>:
    row <- sql """
      SELECT id FROM users WHERE username = ${name} LIMIT 1
    """
    return availability(row, name)

def available(result: Result<&2, &2, String, Gen.AccountUsername>) -> IO(NameResult):
  match result:
    case Fail{_}:
      do IO<NameResult>:
        return Fail{InvalidName{}}
    case Done{name}:
      check_available(name)

def username(value: Gen.AccountUsername) -> IO(NameResult):
  available(Validation.username(value))

def email_result(result: Result<&2, &2, String, Gen.Email>) -> Result<&2, &2, EmailError, Gen.Email>:
  match result:
    case Fail{_}: Fail{InvalidEmail{}}
    case Done{address}: Done{address}

def email(value: Gen.Email) -> IO(Result<&2, &2, EmailError, Gen.Email>):
  do IO<Result<&2, &2, EmailError, Gen.Email>>:
    return email_result(Validation.email(value))
