import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Text as Text
import Bwf.Sql as Sql
import Bwf.Auth as Auth
import Bwf.Controller as Controller
import ../../../Model/Account/Validation.bend as Validation

def redirect_profile(result: Sql.Outcome(Api.Username)) -> Api.SettingsResponse:
  match result:
    case Done{username}: Api.Settings303{Contract.To{Api.target_profile(username, None{})}}
    case Fail{_}: Api.Settings500{"Request failed"}

def saved(account: Sql.Outcome(Maybe<&2, String>)) -> Api.SettingsResponse:
  match account:
    case Done{Some{username}}: redirect_profile(Api.make_Username(username))
    case Done{None{}}: Api.Settings409{"Username or email is already in use"}
    case Fail{_}: Api.Settings500{"Request failed"}

def write(context: Controller.SignedIn, profile: Api.AccountSettings, hash: String) -> IO(Api.SettingsResponse):
  Controller.SignedIn{database, raw_user, _} = context
  Api.AccountSettings{+username, +email, bio, image} = profile
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  do IO<Api.SettingsResponse>:
    account <- sql(database) """
      UPDATE users SET username = ${username}, email = ${email}, bio = NULLIF(${bio}, ''), image = NULLIF(${image}, ''),
        password_hash = COALESCE(NULLIF(${hash}, ''), password_hash)
      WHERE id = ${user}
        AND NOT EXISTS (SELECT FROM users WHERE id <> ${user} AND (username = ${username} OR email = ${email}))
      RETURNING username
    """
    return saved(account)

def write_hash(context: Controller.SignedIn, profile: Api.AccountSettings, result: Result<&1, &1, U32 & String, String>) -> IO(Api.SettingsResponse):
  match result:
    case Fail{_}:
      do IO<Api.SettingsResponse>:
        return Api.Settings500{"Request failed"}
    case Done{hash}: write(context, profile, hash)

def save_valid(valid: Bool, empty_password: Bool, context: Controller.SignedIn, profile: Api.AccountSettings, password: String) -> IO(Api.SettingsResponse):
  match valid empty_password:
    case False{} _:
      do IO<Api.SettingsResponse>:
        return Api.Settings422{"Check the profile fields and password length"}
    case True{} True{}: write(context, profile, "")
    case True{} False{}:
      do IO<Api.SettingsResponse>:
        result : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        write_hash(context, profile, result)

def action(context: Controller.SignedIn, input: Api.SettingsForm) -> IO(Api.SettingsResponse):
  Api.SettingsForm{name, address, about, picture, secret} = input
  +username = String.trim(name)
  +email = Validation.normalize_email(address)
  +bio = String.trim(Text.value_or(about, ""))
  +image = String.trim(Text.value_or(picture, ""))
  profile = {Api.AccountSettings{username, email, bio, image} : Api.AccountSettings}
  +password = Text.value_or(secret, "")
  +empty_password = String.is_empty(password)
  valid_image = String.is_empty(image) || String.starts_with(image, "https://") || String.starts_with(image, "http://")
  valid = Validation.valid_username(username) && Validation.valid_email(email) && Nat.is_le(String.length(bio), 4000n)
    && valid_image && Nat.is_le(String.length(image), 2048n) && (empty_password || Validation.valid_password(password))
  save_valid(valid, empty_password, context, profile, password)
