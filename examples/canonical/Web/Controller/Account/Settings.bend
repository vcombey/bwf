import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Auth.bend as Auth
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../View/Account.bsx as AccountView
import ./Register.bend as Register

def page(account: Sql.Outcome(Maybe<&2, Journal.Settings>)) -> Api.MemberPageResponse:
  match account:
    case Done{Some{profile}}: Api.MemberPage200{"Settings", AccountView.settings(profile)}
    case _: Api.MemberPage500{"Request failed"}

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  Controller.SignedIn{database, user, _} = context
  do IO<Api.MemberPageResponse>:
    profile <- sql(database) as Journal.Settings """
      SELECT username, email, COALESCE(bio, '') AS bio, COALESCE(image, '') AS image
      FROM users WHERE id = ${user}
    """
    return page(profile)

def redirect_profile(result: Sql.Outcome(Api.Username)) -> Api.SettingsResponse:
  match result:
    case Done{username}: Api.Settings303{Contract.To{Api.target_profile(username, None{})}}
    case Fail{_}: Api.Settings500{"Request failed"}

def saved(account: Sql.Outcome(Maybe<&2, String>)) -> Api.SettingsResponse:
  match account:
    case Done{Some{username}}: redirect_profile(Api.make_Username(username))
    case Done{None{}}: Api.Settings409{"Username or email is already in use"}
    case Fail{_}: Api.Settings500{"Request failed"}

def write(context: Controller.SignedIn, profile: Journal.Settings, hash: String) -> IO(Api.SettingsResponse):
  Controller.SignedIn{database, +user, _} = context
  Journal.Settings{+username, +email, bio, image} = profile
  do IO<Api.SettingsResponse>:
    account <- sql(database) """
      UPDATE users SET username = ${username}, email = ${email}, bio = NULLIF(${bio}, ''), image = NULLIF(${image}, ''),
        password_hash = COALESCE(NULLIF(${hash}, ''), password_hash)
      WHERE id = ${user}
        AND NOT EXISTS (SELECT FROM users WHERE id <> ${user} AND (username = ${username} OR email = ${email}))
      RETURNING username
    """
    return saved(account)

def write_hash(context: Controller.SignedIn, profile: Journal.Settings, result: Result<&1, &1, U32 & String, String>) -> IO(Api.SettingsResponse):
  match result:
    case Fail{_}: IO.pure(Api.SettingsResponse, Api.Settings500{"Request failed"})
    case Done{hash}: write(context, profile, hash)

def save_valid(valid: Bool, empty_password: Bool, context: Controller.SignedIn, profile: Journal.Settings, password: String) -> IO(Api.SettingsResponse):
  match valid empty_password:
    case False{} _: IO.pure(Api.SettingsResponse, Api.Settings422{"Check the profile fields and password length"})
    case True{} True{}: write(context, profile, "")
    case True{} False{}:
      do IO<Api.SettingsResponse>:
        result : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        write_hash(context, profile, result)

def save(context: Controller.SignedIn, input: Api.SettingsForm) -> IO(Api.SettingsResponse):
  Api.SettingsForm{name, address, about, picture, secret} = input
  +username = String.trim(name)
  +email = String.to_lower(String.trim(address))
  +bio = String.trim(Text.value_or(about, ""))
  +image = String.trim(Text.value_or(picture, ""))
  profile = {Journal.Settings{username, email, bio, image} : Journal.Settings}
  +password = Text.value_or(secret, "")
  +empty_password = String.is_empty(password)
  valid_image = String.is_empty(image) || String.starts_with(image, "https://") || String.starts_with(image, "http://")
  valid = Register.valid_username(username) && Register.valid_email(email) && Nat.is_le(String.length(bio), 4000n)
    && valid_image && Nat.is_le(String.length(image), 2048n) && (empty_password || Register.valid_password(password))
  save_valid(valid, empty_password, context, profile, password)
