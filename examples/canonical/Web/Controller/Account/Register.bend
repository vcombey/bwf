import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Auth.bend as Auth
import ../../../Application/Journal.bend as Journal
import ./Authentication.bend as Authentication

type Registration is Data:
  Registration{username: String, email: String, password: String}

def decode_form(fields: List<&2, Text.Field>) -> Sql.Outcome(Registration):
  +values = fields
  Done{Registration{String.trim(Journal.value(values, "username")), String.to_lower(String.trim(Journal.value(values, "email"))), Journal.value(values, "password")}}

def valid_username(+username: String) -> Bool:
  Nat.is_ge(String.length(username), 1n) && Nat.is_le(String.length(username), 64n)

def valid_email(+email: String) -> Bool:
  String.contains(email, "@") && Nat.is_le(String.length(email), 254n)

def valid_password(+password: String) -> Bool:
  Nat.is_ge(String.length(password), 8n) && Nat.is_le(String.length(password), 256n)

def registered(result: Sql.Outcome(Maybe<&2, String>), context: Controller.Context) -> IO(Controller.Response):
  match result:
    case Fail{_}: IO.pure(Controller.Response, Controller.server_error())
    case Done{Some{id}}: Authentication.connect(context, id)
    case Done{None{}}: IO.pure(Controller.Response, Controller.text(409, "Username or email is already in use"))

def store_account(result: Result<&1, &1, U32 & String, String>, +context: Controller.Context, username: String, email: String) -> IO(Controller.Response):
  match result:
    case Fail{_}: IO.pure(Controller.Response, Controller.server_error())
    case Done{hash}:
      do IO<Controller.Response>:
        row <- sql """
          INSERT INTO users (username, email, password_hash)
          VALUES (${username}, ${email}, ${hash})
          ON CONFLICT DO NOTHING RETURNING id
        """
        registered(row, context)

def register_valid(valid: Bool, context: Controller.Context, username: String, email: String, password: String) -> IO(Controller.Response):
  match valid:
    case False{}: IO.pure(Controller.Response, Controller.text(422, "Enter a username, valid email, and password of 8 to 256 characters"))
    case True{}:
      do IO<Controller.Response>:
        hash : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        store_account(hash, context, username, email)

def action(context: Controller.Context, params: Unit, input: Registration) -> IO(Controller.Response):
  Registration{+username, +email, +password} = input
  register_valid(valid_username(username) && valid_email(email) && valid_password(password), context, username, email, password)
