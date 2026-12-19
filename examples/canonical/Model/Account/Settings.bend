import Base
import ../../Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import ./Validation.bend as Validation

type UsernameError is Data:
  InvalidName{}
  Taken{}
  NameCheckFailed{}

type EmailError is Data:
  InvalidEmail{}
  EmailTaken{}
  EmailCheckFailed{}

type ImageError is Data:
  InvalidImage{}

def BusinessError(field: Gen.SettingsFormField) -> Data:
  match field:
    case Gen.SettingsFormFieldUsername{}: UsernameError
    case Gen.SettingsFormFieldEmail{}: EmailError
    case Gen.SettingsFormFieldImage{}: ImageError
    case Gen.SettingsFormFieldBio{}: Empty
    case Gen.SettingsFormFieldPassword{}: Empty

def username_owner(user: Gen.UserId, name: Gen.AccountUsername) -> IO(Sql.Outcome(Maybe<&2, Gen.UserId>)):
  do IO<Sql.Outcome(Maybe<&2, Gen.UserId>)>:
    row <- sql """
      SELECT id FROM users WHERE username = ${name} AND id <> ${user} LIMIT 1
    """
    return row

def email_owner(user: Gen.UserId, address: Gen.Email) -> IO(Sql.Outcome(Maybe<&2, Gen.UserId>)):
  do IO<Sql.Outcome(Maybe<&2, Gen.UserId>)>:
    row <- sql """
      SELECT id FROM users WHERE email = ${address} AND id <> ${user} LIMIT 1
    """
    return row

def available(~T: Data, ~E: Data, value: T, owner: Sql.Outcome(Maybe<&2, Gen.UserId>),
              taken: E, unavailable: E) -> Result<&2, &2, E, T>:
  match owner:
    case Done{None{}}: Done{value}
    case Done{Some{_}}: Fail{taken}
    case Fail{_}: Fail{unavailable}

def check(~T: Data, ~E: Data, normalized: Result<&2, &2, String, T>,
          lookup: T -> IO(Sql.Outcome(Maybe<&2, Gen.UserId>)),
          invalid: E, taken: E, unavailable: E) -> IO(Result<&2, &2, E, T>):
  match normalized:
    case Fail{_}:
      do IO<Result<&2, &2, E, T>>:
        return Fail{invalid}
    case Done{+value}:
      do IO<Result<&2, &2, E, T>>:
        owner : Sql.Outcome(Maybe<&2, Gen.UserId>) <- lookup(value)
        return available(~T, ~E, value, owner, taken, unavailable)

def username(user: Gen.UserId, value: Gen.AccountUsername) -> IO(Result<&2, &2, UsernameError, Gen.AccountUsername>):
  check(~Gen.AccountUsername, ~UsernameError, Validation.username(value), username_owner(user),
    InvalidName{}, Taken{}, NameCheckFailed{})

def email(user: Gen.UserId, value: Gen.Email) -> IO(Result<&2, &2, EmailError, Gen.Email>):
  check(~Gen.Email, ~EmailError, Validation.email(value), email_owner(user),
    InvalidEmail{}, EmailTaken{}, EmailCheckFailed{})

def image(value: Maybe<&2, Gen.ProfileImage>) -> IO(Result<&2, &2, ImageError, Maybe<&2, Gen.ProfileImage>>):
  match value:
    case None{}:
      do IO<Result<&2, &2, ImageError, Maybe<&2, Gen.ProfileImage>>>:
        return Done{None{}}
    case Some{+picture}:
      +link = String.trim(Gen.encode_ProfileImage(picture))
      do IO<Result<&2, &2, ImageError, Maybe<&2, Gen.ProfileImage>>>:
        return Text.choose(Result<&2, &2, ImageError, Maybe<&2, Gen.ProfileImage>>,
          String.is_empty(link) || String.starts_with(link, "https://") || String.starts_with(link, "http://"),
          Done{Some{picture}}, Fail{InvalidImage{}})
