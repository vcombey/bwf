import Base
import ../../Gen.bend as Gen

import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Auth.bend as Auth
import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ../../Model/Account/Validation.bend as Validation

type Changes is Data:
  Changes{username: Gen.AccountUsername, email: Gen.Email, bio: String, image: String}

def saved(account: Sql.Outcome(Maybe<&2, Gen.Username>)) -> Gen.SettingsResponse:
  match account:
    case Done{Some{username}}: Gen.Settings303{Contract.To{Gen.target_profile(username, None{})}}
    case Done{None{}}: Gen.Settings409{"Username or email is already in use"}
    case Fail{_}: Gen.Settings500{}

def write(context: Controller.SignedIn, +username: Gen.AccountUsername, +email: Gen.Email, bio: String, image: String, hash: String) -> IO(Gen.SettingsResponse):
  Controller.SignedIn{_, +user, _} = context
  do IO<Gen.SettingsResponse>:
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
    return saved(account)

def write_hash(context: Controller.SignedIn, profile: Changes, result: Result<&1, &1, U32 & String, String>) -> IO(Gen.SettingsResponse):
  Changes{username, email, bio, image} = profile
  match result:
    case Fail{_}:
      do IO<Gen.SettingsResponse>:
        return Gen.Settings500{}
    case Done{hash}: write(context, username, email, bio, image, hash)

def trimmed(~A: Data, ~encode: A -> String, value: Maybe<&2, A>) -> String:
  match value:
    case None{}: ""
    case Some{item}: String.trim(encode(item))

def profile(name: Gen.AccountUsername, address: Gen.Email, about: Maybe<&2, Gen.Bio>, picture: Maybe<&2, Gen.ProfileImage>) -> Result<&2, &2, String, Changes>:
  bio = trimmed(~Gen.Bio, ~Gen.encode_Bio, about)
  +image = trimmed(~Gen.ProfileImage, ~Gen.encode_ProfileImage, picture)
  do Result<&2, &2, String, Changes>:
    username : Gen.AccountUsername <- Validation.username(name)
    email : Gen.Email <- Validation.email(address)
    _ : Unit <- Text.choose(Result<&2, &2, String, Unit>,
      String.is_empty(image) || String.starts_with(image, "https://") || String.starts_with(image, "http://"),
      Done{Unit{}}, Fail{"Use an HTTP or HTTPS profile image URL"})
    return Changes{username, email, bio, image}

def save(context: Controller.SignedIn, account: Result<&2, &2, String, Changes>, password: Maybe<&2, Gen.NewPassword>) -> IO(Gen.SettingsResponse):
  match account password:
    case Fail{_} _:
      do IO<Gen.SettingsResponse>:
        return Gen.Settings422{"Check the profile fields"}
    case Done{Changes{username, email, bio, image}} None{}: write(context, username, email, bio, image, "")
    case Done{values} Some{secret}:
      do IO<Gen.SettingsResponse>:
        result : Result<&1, &1, U32 & String, String> <- Auth.hash(Gen.encode_NewPassword(secret))
        write_hash(context, values, result)

def action(context: Controller.SignedIn, input: Gen.SettingsForm) -> IO(Gen.SettingsResponse):
  Gen.SettingsForm{name, address, about, picture, password} = input
  save(context, profile(name, address, about, picture), password)
