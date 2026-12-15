import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Sql.bend as Sql
import bend-web-framework@0.1.1.0/Auth.bend as Auth
import bend-web-framework@0.1.1.0/Controller.bend as Controller

import ../../Model/Account/Validation.bend as Validation

def redirect_profile(result: Sql.Outcome(GenApi.Username)) -> GenApi.SettingsResponse:
  match result:
    case Done{username}: GenApi.Settings303{Contract.To{GenApi.target_profile(username, None{})}}
    case Fail{_}: GenApi.Settings500{"Request failed"}

def saved(account: Sql.Outcome(Maybe<&2, String>)) -> GenApi.SettingsResponse:
  match account:
    case Done{Some{username}}: redirect_profile(GenApi.make_Username(username))
    case Done{None{}}: GenApi.Settings409{"Username or email is already in use"}
    case Fail{_}: GenApi.Settings500{"Request failed"}

def write(context: Controller.SignedIn, profile: GenApi.AccountSettings, hash: String) -> IO(GenApi.SettingsResponse):
  Controller.SignedIn{_, raw_user, _} = context
  GenApi.AccountSettings{+username, +email, bio, image} = profile
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  do IO<GenApi.SettingsResponse>:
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
          SELECT
          FROM
            users
          WHERE
            id <> ${user}
            AND (
              username = ${username}
              OR email = ${email}
            )
        )
      RETURNING
        username
    """
    return saved(account)

def write_hash(context: Controller.SignedIn, profile: GenApi.AccountSettings, result: Result<&1, &1, U32 & String, String>) -> IO(GenApi.SettingsResponse):
  match result:
    case Fail{_}:
      do IO<GenApi.SettingsResponse>:
        return GenApi.Settings500{"Request failed"}
    case Done{hash}: write(context, profile, hash)

def trimmed(~A: Data, ~encode: A -> String, value: Maybe<&2, A>) -> String:
  match value:
    case None{}: ""
    case Some{item}: String.trim(encode(item))

def profile(name: GenApi.AccountUsername, address: GenApi.Email, about: Maybe<&2, GenApi.Bio>, picture: Maybe<&2, GenApi.ProfileImage>) -> Result<&2, &2, String, GenApi.AccountSettings>:
  bio = trimmed(~GenApi.Bio, ~GenApi.encode_Bio, about)
  +image = trimmed(~GenApi.ProfileImage, ~GenApi.encode_ProfileImage, picture)
  do Result<&2, &2, String, GenApi.AccountSettings>:
    username : GenApi.AccountUsername <- Validation.username(name)
    email : GenApi.Email <- Validation.email(address)
    _ : Unit <- Text.choose(Result<&2, &2, String, Unit>,
      String.is_empty(image) || String.starts_with(image, "https://") || String.starts_with(image, "http://"),
      Done{Unit{}}, Fail{"Use an HTTP or HTTPS profile image URL"})
    return GenApi.AccountSettings{GenApi.encode_AccountUsername(username), GenApi.encode_Email(email), bio, image}

def save(context: Controller.SignedIn, account: Result<&2, &2, String, GenApi.AccountSettings>, password: Maybe<&2, GenApi.NewPassword>) -> IO(GenApi.SettingsResponse):
  match account password:
    case Fail{_} _:
      do IO<GenApi.SettingsResponse>:
        return GenApi.Settings422{"Check the profile fields"}
    case Done{values} None{}: write(context, values, "")
    case Done{values} Some{secret}:
      do IO<GenApi.SettingsResponse>:
        result : Result<&1, &1, U32 & String, String> <- Auth.hash(GenApi.encode_NewPassword(secret))
        write_hash(context, values, result)

def action(context: Controller.SignedIn, input: GenApi.SettingsForm) -> IO(GenApi.SettingsResponse):
  GenApi.SettingsForm{name, address, about, picture, password} = input
  save(context, profile(name, address, about, picture), password)
