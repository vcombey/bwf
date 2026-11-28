import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Auth.bend as Auth
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../Routes.bend as Routes
import ../../View/Account.bsx as AccountView
import ./Register.bend as Register

type Form is Data:
  Form{profile: Journal.Settings, password: String}

def decode_form(fields: List<&2, Text.Field>) -> Sql.Outcome(Form):
  +values = fields
  Done{Form{Journal.Settings{String.trim(Journal.value(values, "username")), String.to_lower(String.trim(Journal.value(values, "email"))),
    String.trim(Journal.value(values, "bio")), String.trim(Journal.value(values, "image"))}, Journal.value(values, "password")}}

def page(account: Sql.Outcome(Maybe<&2, Journal.Settings>)) -> Controller.Response:
  match account:
    case Done{Some{profile}}: Controller.render("Settings", AccountView.settings(profile))
    case _: Controller.server_error()

def action(context: Controller.SignedIn, params: Unit) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  do IO<Controller.Response>:
    profile : Sql.Outcome(Maybe<&2, Journal.Settings>) <- Journal.settings(database, user)
    return page(profile)

def saved(account: Sql.Outcome(Maybe<&2, String>)) -> Controller.Response:
  match account:
    case Done{Some{username}}: Controller.redirect_to(String, Routes.profile(), username)
    case Done{None{}}: Controller.text(409, "Username or email is already in use")
    case Fail{_}: Controller.server_error()

def write(context: Controller.SignedIn, profile: Journal.Settings, hash: String) -> IO(Controller.Response):
  Controller.SignedIn{database, +user, _} = context
  Journal.Settings{+username, +email, bio, image} = profile
  do IO<Controller.Response>:
    account <- sql(database) """
      UPDATE users SET username = ${username}, email = ${email}, bio = NULLIF(${bio}, ''), image = NULLIF(${image}, ''),
        password_hash = COALESCE(NULLIF(${hash}, ''), password_hash)
      WHERE id = ${user}
        AND NOT EXISTS (SELECT FROM users WHERE id <> ${user} AND (username = ${username} OR email = ${email}))
      RETURNING username
    """
    return saved(account)

def write_hash(context: Controller.SignedIn, profile: Journal.Settings, result: Result<&1, &1, U32 & String, String>) -> IO(Controller.Response):
  match result:
    case Fail{_}: IO.pure(Controller.Response, Controller.server_error())
    case Done{hash}: write(context, profile, hash)

def save_valid(valid: Bool, empty_password: Bool, context: Controller.SignedIn, profile: Journal.Settings, password: String) -> IO(Controller.Response):
  match valid empty_password:
    case False{} _: IO.pure(Controller.Response, Controller.text(422, "Check the profile fields and password length"))
    case True{} True{}: write(context, profile, "")
    case True{} False{}:
      do IO<Controller.Response>:
        result : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        write_hash(context, profile, result)

def save(context: Controller.SignedIn, params: Unit, input: Form) -> IO(Controller.Response):
  Form{+profile, +password} = input
  Journal.Settings{username, email, bio, +image} = profile
  +empty_password = String.is_empty(password)
  valid_image = String.is_empty(image) || String.starts_with(image, "https://") || String.starts_with(image, "http://")
  valid = Register.valid_username(username) && Register.valid_email(email) && Nat.is_le(String.length(bio), 4000n)
    && valid_image && Nat.is_le(String.length(image), 2048n) && (empty_password || Register.valid_password(password))
  save_valid(valid, empty_password, context, profile, password)
