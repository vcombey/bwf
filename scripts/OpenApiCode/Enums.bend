import Base
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Document.bend as Doc
import ./Routes.bend as Routes
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Symbols is Data:
  Symbols{declarations: List<&2, String>, constructors: List<&2, String>}

@unsafe
def scanned(lines: List<&2, String>, in_type: Bool, declarations: List<&2, String>, tags: List<&2, String>) -> Symbols:
  match lines:
    case Nil{}: Symbols{declarations, tags}
    case +line <> +rest:
      +type_line = String.starts_with(line, "type ")
      +definition = String.starts_with(line, "def ")
      +indented = in_type && String.starts_with(line, "  ")
      +start = Text.choose(Nat, type_line, 5n, Text.choose(Nat, definition, 4n, 2n))
      next_symbol(Lex.token(Lex.Cursor{String.drop(line, start), 0n}, Lex.Qualified{}),
        type_line, definition, indented, rest, declarations, tags)

@unsafe
def next_symbol(token: String & Lex.Cursor, +type_line: Bool, definition: Bool, +indented: Bool,
                rest: List<&2, String>, +declarations: List<&2, String>, +tags: List<&2, String>) -> Symbols:
  (+word, end) = token
  scanned(rest, type_line || indented,
    Text.choose(List<&2, String>, type_line || definition, word <> declarations, declarations),
    Text.choose(List<&2, String>, indented && Bool.not(String.is_empty(word)) && Lex.begins(end, "{"), word <> tags, tags))

def lookup(names: List<&2, String>, name: String) -> Bool:
  List.contains(~String, ~String.eq, names, name)

def duplicate(names: List<&2, String>) -> String:
  match names:
    case Nil{}: ""
    case +name <> +rest: Lex.select(String, lookup(rest, name), _ => name, _ => duplicate(rest))

def candidate(raw: String) -> String:
  +value = raw
  Text.choose(String, String.is_empty(value), "EmptyValue", Names.type_name(value))

def utf8_hex(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{c, rest}: String.to_lower(String.join(String.split(Text.encode_code(Char.to_u32(c)), '%'), "")) ++ utf8_hex(rest)

@unsafe
def available(+name: String, +reserved: List<&2, String>) -> String:
  Lex.select(String, lookup(reserved, name), _ => available(name ++ "_", reserved), _ => name)

def count(names: List<&2, String>, +key: String) -> U32:
  match names:
    case Nil{}: 0
    case name <> rest: U32.add(Bool.to_u32(String.eq(name, key)), count(rest, key))

def tags_for(values: List<&2, String>, rest: List<&2, String>) -> List<&2, String>:
  match values:
    case Nil{}: rest
    case value <> tail: candidate(value) <> tags_for(tail, rest)

def candidates(items: List<&2, Json.Json>) -> List<&2, String>:
  match items:
    case Json.Arr{_ <> Json.Arr{values} <> Nil{}} <> rest:
      tags_for(Doc.strings(values), candidates(rest))
    case _: []

def enum_tags(values: List<&2, String>, +family: String, +all_names: List<&2, String>, +reserved: List<&2, String>) -> List<&2, Text.Field>:
  match values:
    case Nil{}: []
    case +value <> rest:
      +name = candidate(value)
      tag = Lex.select(String, U32.is_gt(count(all_names, name), 1) || String.starts_with(name, "BwfEnum_"),
        _ => available("BwfEnum_" ++ utf8_hex(family) ++ "_" ++ utf8_hex(value), reserved), _ => name)
      Text.Field{tag, String.quote(value)} <> enum_tags(rest, family, all_names, reserved)

type Part is Data:
  Tag{}
  Encode{}
  Decode{}

def lines(tags: List<&2, Text.Field>, +part: Part) -> List<&2, String>:
  match tags part:
    case Nil{} _: []
    case Text.Field{name, _} <> rest Tag{}: ("  " ++ name ++ "{}") <> lines(rest, part)
    case Text.Field{name, value} <> rest Encode{}: ("    case " ++ name ++ "{}: " ++ value) <> lines(rest, part)
    case Text.Field{name, value} <> rest Decode{}: ("    case " ++ value ++ ": Done{" ++ name ++ "{}}") <> lines(rest, part)

def decoder(tags: List<&2, Text.Field>, result: String, failure: String) -> String:
  match tags:
    case Text.Field{name, value} <> Nil{}:
      "  Text.choose(" ++ result ++ ", String.eq(s, " ++ value ++ "), Done{" ++ name ++ "{}}, " ++ failure ++ ")"
    case _: "  match s:\n" ++ String.join(lines(tags, Decode{}), "\n") ++ "\n    case _: " ++ failure

def emit(+family: String, +tags: List<&2, Text.Field>) -> String:
  +result = Routes.result(family)
  "type " ++ family ++ " is Data:\n" ++ String.join(lines(tags, Tag{}), "\n") ++
    "\n\ndef encode_" ++ family ++ "(value: " ++ family ++ ") -> String:\n  match value:\n" ++ String.join(lines(tags, Encode{}), "\n") ++
    "\n\ndef decode_" ++ family ++ "(s: String) -> " ++ result ++ ":\n" ++ decoder(tags, result, "Fail{\"Invalid " ++ family ++ "\"}")

def enums(items: List<&2, Json.Json>, +all_names: List<&2, String>, +reserved: List<&2, String>, built: List<&2, String>) -> List<&2, String>:
  match items:
    case Json.Arr{Json.Str{+family} <> Json.Arr{values} <> Nil{}} <> rest:
      enums(rest, all_names, reserved, emit(family, enum_tags(Doc.strings(values), family, all_names, reserved)) <> built)
    case _: built

def family_names(items: List<&2, Json.Json>) -> List<&2, String>:
  match items:
    case Json.Arr{Json.Str{+name} <> _} <> rest: name <> ("encode_" ++ name) <> ("decode_" ++ name) <> family_names(rest)
    case _: []

# Constructors brought into every generated module by import Base (Bend 2.0.41).
def base_tags() -> List<&2, String>:
  ["ALeaf", "ANode", "App", "Chr", "Close", "Con", "Done", "EQ", "Emit", "Exit",
   "F32", "Fail", "False", "Focus", "GT", "Halt", "Inl", "Inr", "Key", "LT",
   "Leave", "Look", "Lost", "MLeaf", "MNode", "MTip", "Move", "Nil", "None", "Pix",
   "Press", "Qua", "Ready", "SCon", "SNil", "Scroll", "Some", "Succ", "Text", "True",
   "Tuple", "U32", "Unit", "WCon", "WNil", "Wait", "Zero"]

def checked(symbols: Symbols, +items: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, String>>:
  match symbols:
    case Symbols{defs, +tags}:
      +conflict = duplicate("document_json" <> List.append(&2, String, defs, family_names(items)))
      +tag = duplicate(tags)
      Lex.select(Result<&2, &2, String, List<&2, String>>, String.is_empty(conflict) && String.is_empty(tag),
        _ => Done{enums(items, List.concat(&2, String, [base_tags(), tags, candidates(items)]), tags, [])},
        _ => Fail{"Conflicting generated Bend declarations: " ++ Text.choose(String, String.is_empty(conflict), tag, conflict)})
