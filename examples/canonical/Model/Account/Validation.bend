import Base
import ../../Gen/Api.bend as GenApi

def normalize_email(email: String) -> String:
  String.to_lower(String.trim(email))

def username(value: GenApi.AccountUsername) -> Result<&2, &2, String, GenApi.AccountUsername>:
  GenApi.make_AccountUsername(String.trim(GenApi.encode_AccountUsername(value)))

def email(value: GenApi.Email) -> Result<&2, &2, String, GenApi.Email>:
  GenApi.make_Email(normalize_email(GenApi.encode_Email(value)))
