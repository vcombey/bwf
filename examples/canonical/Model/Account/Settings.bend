import Base
import ../../Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Text.bend as Text
import ./Validation.bend as Validation

type UsernameError is Data:
  InvalidName{}

type EmailError is Data:
  InvalidEmail{}

type ImageError is Data:
  InvalidImage{}

def BusinessError(field: Gen.SettingsFormField) -> Data:
  match field:
    case Gen.SettingsFormFieldUsername{}: UsernameError
    case Gen.SettingsFormFieldEmail{}: EmailError
    case Gen.SettingsFormFieldImage{}: ImageError
    case Gen.SettingsFormFieldBio{}: Empty
    case Gen.SettingsFormFieldPassword{}: Empty

def normalized(~T: Data, ~E: Data, error: E, result: Result<&2, &2, String, T>) -> Result<&2, &2, E, T>:
  match result:
    case Fail{_}: Fail{error}
    case Done{value}: Done{value}

def username(value: Gen.AccountUsername) -> IO(Result<&2, &2, UsernameError, Gen.AccountUsername>):
  do IO<Result<&2, &2, UsernameError, Gen.AccountUsername>>:
    return normalized(~Gen.AccountUsername, ~UsernameError, InvalidName{}, Validation.username(value))

def email(value: Gen.Email) -> IO(Result<&2, &2, EmailError, Gen.Email>):
  do IO<Result<&2, &2, EmailError, Gen.Email>>:
    return normalized(~Gen.Email, ~EmailError, InvalidEmail{}, Validation.email(value))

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
