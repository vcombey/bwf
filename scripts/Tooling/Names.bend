import Base
import ./Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def lower_hex(digit: U32) -> String:
  String.to_lower(Text.hex(digit))

@unsafe
def hex(+code: U32) -> String:
  Lex.select(String, U32.is_lt(code, 16), _ => lower_hex(code),
    _ => hex(U32.div(code, 16)) ++ lower_hex(U32.mod(code, 16)))

def identifier_tail(text: String) -> Bool:
  match text:
    case SNil{}: True{}
    case SCon{+c, rest}: (Lex.identifier_start(c) || Char.is_digit(c)) && identifier_tail(rest)

def simple_identifier(text: String) -> Bool:
  match text:
    case SNil{}: False{}
    case SCon{c, rest}: Lex.identifier_start(c) && identifier_tail(rest)

def escape_name(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{+c, rest}:
      Text.choose(String, Char.is_alpha(c) || Char.is_digit(c), Char.show(c), "_" ++ hex(Char.to_u32(c)) ++ "_") ++ escape_name(rest)

def base_name(text: String) -> Bool:
  List.contains(~String, ~String.eq,
    ["Data","Type","Kind","Empty","Unit","Bool","Cmp","Either","Sigma","Nat","Maybe","Result","List","U32","F32",
     "Char","String","Array","Image","Event","Map","IO","App","Pair","File","Some","None","Done","Fail","True",
     "False","LT","EQ","GT","Inl","Inr","Tuple","Zero","Succ","Nil","Con","WNil","WCon","Chr","SNil","SCon",
     "MTip","MLeaf","MNode","Emit","Halt"], text)

def identifier(+text: String) -> String:
  +reserved = List.contains(~String, ~String.eq, ["_","type","def","match","case","do","return","import","as","if","else"], text)
  Text.choose(String, simple_identifier(text) && Bool.not(reserved || String.starts_with(text, "bwf_")), text,
    "bwf_" ++ escape_name(text))

def ascii_bytes(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{c, tail}:
      +code = Char.to_u32(c)
      lower_hex(U32.div(code, 16)) ++ lower_hex(U32.mod(code, 16)) ++ ascii_bytes(tail)

def first_upper(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{c, tail}: SCon{Char.to_upper(c), tail}

def model_type(+name: String, +label: String) -> String:
  Text.choose(String, base_name(label) || String.starts_with(label, "BwfBase_"), "BwfBase_" ++ ascii_bytes(name), label)

def type_name(text: String) -> String:
  +name = identifier(text)
  model_type(name, first_upper(name))
