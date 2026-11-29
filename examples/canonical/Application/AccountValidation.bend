import Base
import ./Journal.openapi.yaml as Api

def valid_username(+username: String) -> Bool:
  Api.valid_Username(username) && Nat.is_le(String.length(username), 64n)

def valid_email(+email: String) -> Bool:
  String.contains(email, "@") && Nat.is_le(String.length(email), 254n)

def valid_password(+password: String) -> Bool:
  Nat.is_ge(String.length(password), 8n) && Nat.is_le(String.length(password), 256n)
