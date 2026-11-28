import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ./Session.bend as Session
import ./Crypto.bend as Crypto

def validate(session: Session.Session, request: Http.Request, fields: List<&2, Text.Field>) -> IO(Bool):
  +submitted = Text.value_or(Text.lookup(fields, "_csrf"), Text.value_or(Http.header(request, "x-csrf-token"), ""))
  Crypto.equal(Session.csrf_token(session), submitted)
