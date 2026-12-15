import Base
import bend-web-framework@0.1.2.0/Url.bend as Url

def value(result: Result<&1, &1, U32 & String, String>, fallback: String) -> String:
  match result:
    case Done{v}: v
    case Fail{_}: fallback

def string(name: String, fallback: String) -> IO(String):
  do IO<String>:
    raw : Result<&1, &1, U32 & String, String> <- IO.get_env(name)
    return value(raw, fallback)

def nonempty(name: String, raw: String) -> IO(String):
  match raw:
    case SNil{}: IO.die(String, 1, "Missing " ++ name)
    case SCon{c, rest}: do IO<String>: return SCon{c, rest}

def required(+name: String) -> IO(String):
  do IO<String>:
    raw : String <- string(name, "")
    nonempty(name, raw)

def boolean(name: String, raw: String) -> IO(Bool):
  match raw:
    case "1": do IO<Bool>: return True{}
    case "0": do IO<Bool>: return False{}
    case "true": do IO<Bool>: return True{}
    case "false": do IO<Bool>: return False{}
    case _: IO.die(Bool, 1, name ++ " must be true, false, 1 or 0")

def fallback_bool(b: Bool) -> String:
  match b:
    case True{}: "true"
    case False{}: "false"

def bool(+name: String, fallback: Bool) -> IO(Bool):
  do IO<Bool>:
    raw : String <- string(name, fallback_bool(fallback))
    boolean(name, String.to_lower(raw))

def checked_port(valid: Bool, name: String, number: U32) -> IO(U32):
  match valid:
    case True{}: do IO<U32>: return number
    case False{}: IO.die(U32, 1, name ++ " must be an integer from 1 to 65535")

def port(+name: String, fallback: U32) -> IO(U32):
  do IO<U32>:
    raw : String <- string(name, U32.show(fallback))
    +number : U32 = Result.default(&2, &2, String, U32, Url.parse_u32(raw), 0)
    checked_port(U32.is_lt(0, number) && U32.is_le(number, 65535), name, number)
