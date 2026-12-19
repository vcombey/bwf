import Base
import ../../Gen/Types.bend as Gen

type PasswordError is Data:
  InvalidCredentials{}

def BusinessError(field: Gen.CredentialsField) -> Data:
  match field:
    case Gen.CredentialsFieldEmail{}: Empty
    case Gen.CredentialsFieldPassword{}: PasswordError
