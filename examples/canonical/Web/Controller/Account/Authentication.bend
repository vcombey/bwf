import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Routes.bend as Routes

type Credentials is Data:
  Credentials{email: String, password: String}

def decode_credentials(fields: List<&2, Text.Field>) -> Result<&2, &2, String, Credentials>:
  +values = fields
  email = String.to_lower(String.trim(Text.value_or(Text.lookup(values, "email"), "")))
  password = Text.value_or(Text.lookup(values, "password"), "")
  Done{Credentials{email, password}}

def connect(context: Controller.Context, id: String) -> IO(Controller.Response):
  Controller.sign_in(context, id, Controller.redirect_to(Unit, Routes.home(), Unit{}))
