import Base
import ../../libs/http/Text.bend as Text

def location(+parts: List<&2,String>, path: String) -> String:
  +count = List.length(&2,String,parts)
  +last = Maybe.default(&2,String,List.get(&2,String,parts,Nat.sub(count,1n)),"")
  path ++ ":" ++ Nat.show(count) ++ ":" ++ Nat.show(Nat.add(String.length(last),1n))

def at(path: String, source: String, pos: Nat) -> String:
  location(String.lines(String.take(source,pos)),path)

def normalize_newlines(text: String, after_cr: Bool, acc: String) -> String:
  match text:
    case SNil{}: String.reverse(acc)
    case SCon{'\r', rest}: normalize_newlines(rest, True{}, SCon{'\n', acc})
    case SCon{'\n', rest}:
      match after_cr:
        case True{}: normalize_newlines(rest, False{}, acc)
        case False{}: normalize_newlines(rest, False{}, SCon{'\n', acc})
    case SCon{c, rest}: normalize_newlines(rest, False{}, SCon{c, acc})

def normalized(cr: Bool, text: String) -> String:
  match cr:
    case True{}: normalize_newlines(text, False{}, "")
    case False{}: text

def normalize(+text: String) -> String:
  normalized(String.contains(text, "\r"), text)

def decode_bytes(bytes: List<&2, U32>, state: Text.DecodeState) -> Result<&2, &2, String, String>:
  match bytes:
    case Nil{}: Text.decode_done(state)
    case byte <> rest: decode_bytes(rest, Text.decode_byte(state, byte))

def decoded(result: Result<&2, &2, String, String>, error: String) -> IO(String):
  match result:
    case Done{text}:
      do IO<String>:
        return normalize(text)
    case Fail{_}: IO.die(String, 1, error)

def close_source(pair: File & Result<&1, &1, U32 & String, List<&2, U32>>, error: String) -> IO(String):
  (f, content) = pair
  do IO<String>:
    File.close(f)
    bytes : List<&2, U32> <- IO.pass(List<&2, U32>, content)
    decoded(decode_bytes(bytes, Text.Decoding{0, 0, 0, ""}), error)

def read_sized(pair: File & Result<&1, &1, U32 & String, U32>, error: String) -> IO(String):
  (f, length) = pair
  do IO<String>:
    size : U32 <- IO.pass(U32, length)
    read : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(f, size)
    close_source(read, error)

def read(path: String, error: String) -> IO(String):
  do IO<String>:
    f : File <- IO.try(File, File.open(path, "r"))
    pair : File & Result<&1, &1, U32 & String, U32> <- File.size(f)
    read_sized(pair, error)
