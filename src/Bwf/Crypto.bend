import Base

def crypto(operation: U32, a: String, b: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./effs/crypto.c"
  import "./effs/crypto.js"

def password_hash(password: String, salt: String) -> IO(Result<&1, &1, U32 & String, String>):
  crypto(0, password, salt)

def hmac(key: String, message: String) -> IO(Result<&1, &1, U32 & String, String>):
  crypto(1, key, message)

def equal(a: String, b: String) -> IO(Bool):
  do IO<Bool>:
    value : String <- IO.try(String, crypto(2, a, b))
    return String.eq(value, "1")
