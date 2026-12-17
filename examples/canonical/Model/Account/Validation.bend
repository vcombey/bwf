import Base
import ../../Gen/Types.bend as Gen

def normalize_email(email: String) -> String:
  String.to_lower(String.trim(email))

def username(value: Gen.AccountUsername) -> Result<&2, &2, String, Gen.AccountUsername>:
  Gen.make_AccountUsername(String.trim(Gen.encode_AccountUsername(value)))

def email(value: Gen.Email) -> Result<&2, &2, String, Gen.Email>:
  Gen.make_Email(normalize_email(Gen.encode_Email(value)))
