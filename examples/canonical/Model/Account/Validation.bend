import Base
import ../../openapi.yaml as Api

def valid_username(+username: String) -> Bool:
  Api.valid_Username(username) && Nat.is_le(String.length(username), 64n)

def normalize_email(email: String) -> String:
  String.to_lower(String.trim(email))

def valid_email(+email: String) -> Bool:
  String.contains(email, "@") && Nat.is_le(String.length(email), 254n)

def valid_password(+password: String) -> Bool:
  Nat.is_ge(String.length(password), 8n) && Nat.is_le(String.length(password), 256n)
