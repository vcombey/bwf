import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Auth.bend as Auth
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form

import ../../Model/Account/Settings.bend as Settings

def validate(context: Controller.SignedIn, input: Gen.SaveSettingsInput) -> IO(Gen.SaveSettingsValidation(Settings.BusinessError)):
  Controller.SignedIn{_, +user, _} = context
  Gen.fields_SaveSettings(~Settings.BusinessError, input, Settings.username(user), Settings.email(user),
    Form.keep(~Maybe<&2, Gen.Bio>, ~Empty), Settings.image, Form.keep(~Maybe<&2, Gen.NewPassword>, ~Empty))

def conflict(name: Sql.Outcome(Maybe<&2, Gen.UserId>), address: Sql.Outcome(Maybe<&2, Gen.UserId>)) -> Gen.SaveSettingsResult(Settings.BusinessError):
  match name address:
    case Done{Some{_}} _: Fail{Form.Business{Gen.SettingsFormFieldUsername{}, Settings.Taken{}}}
    case _ Done{Some{_}}: Fail{Form.Business{Gen.SettingsFormFieldEmail{}, Settings.EmailTaken{}}}
    case _ _: Done{Gen.SaveSettings500{}}

def saved(account: Sql.Outcome(Maybe<&2, Gen.Username>), +user: Gen.UserId, name: Gen.AccountUsername,
          address: Gen.Email) -> IO(Gen.SaveSettingsResult(Settings.BusinessError)):
  match account:
    case Done{Some{username}}:
      do IO<Gen.SaveSettingsResult(Settings.BusinessError)>:
        return Done{Gen.SaveSettings303{Contract.To{url("/profile/{username}")}}}
    # A concurrent write can win after validation, even after the UPDATE's NOT EXISTS check.
    case _:
      do IO<Gen.SaveSettingsResult(Settings.BusinessError)>:
        by_name : Sql.Outcome(Maybe<&2, Gen.UserId>) <- Settings.username_owner(user, name)
        by_email : Sql.Outcome(Maybe<&2, Gen.UserId>) <- Settings.email_owner(user, address)
        return conflict(by_name, by_email)

def trimmed(~A: Data, ~encode: A -> String, value: Maybe<&2, A>) -> String:
  match value:
    case None{}: ""
    case Some{item}: String.trim(encode(item))

def write(context: Controller.SignedIn, +username: Gen.AccountUsername, +email: Gen.Email,
  about: Maybe<&2, Gen.Bio>, picture: Maybe<&2, Gen.ProfileImage>,
  result: Result<&1, &1, U32 & String, String>) -> IO(Gen.SaveSettingsResult(Settings.BusinessError)):
  Controller.SignedIn{_, +user, _} = context
  match result:
    case Fail{_}:
      do IO<Gen.SaveSettingsResult(Settings.BusinessError)>:
        return Done{Gen.SaveSettings500{}}
    case Done{digest}:
      hash = {Gen.UserPasswordHash{digest, Unit{}} : Gen.UserPasswordHash}
      bio = {Gen.UserBio{trimmed(~Gen.Bio, ~Gen.encode_Bio, about), Unit{}} : Gen.UserBio}
      image = {Gen.UserImage{trimmed(~Gen.ProfileImage, ~Gen.encode_ProfileImage, picture), Unit{}} : Gen.UserImage}
      do IO<Gen.SaveSettingsResult(Settings.BusinessError)>:
        account <- sql """
          UPDATE users
          SET
            username = ${username},
            email = ${email},
            bio = NULLIF(${bio}, ''),
            image = NULLIF(${image}, ''),
            password_hash = COALESCE(NULLIF(${hash}, ''), password_hash)
          WHERE
            id = ${user}
            AND NOT EXISTS (
              SELECT FROM users WHERE id <> ${user} AND (username = ${username} OR email = ${email})
            )
          RETURNING username
        """
        saved(account, user, username, email)

def password_hash(password: Maybe<&2, Gen.NewPassword>) -> IO(Result<&1, &1, U32 & String, String>):
  match password:
    case None{}:
      do IO<Result<&1, &1, U32 & String, String>>:
        return Done{""}
    case Some{secret}: Auth.hash(Gen.encode_NewPassword(secret))

def action(context: Controller.SignedIn, input: Gen.SettingsForm) -> IO(Gen.SaveSettingsResult(Settings.BusinessError)):
  Gen.SettingsForm{name, address, bio, image, password} = input
  do IO<Gen.SaveSettingsResult(Settings.BusinessError)>:
    result : Result<&1, &1, U32 & String, String> <- password_hash(password)
    write(context, name, address, bio, image, result)
