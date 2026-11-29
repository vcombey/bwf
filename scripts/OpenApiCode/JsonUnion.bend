import Base
import ./JsonCode.bend as C
import ./Routes.bend as Routes
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Arm is Data:
  Arm{wire: String, variant: String, child: C.Codec}

def arms(xs: List<&2, Json.Json>, +name: String) -> List<&2, Arm>:
  match xs:
    case Json.Arr{Json.Str{wire} <> Json.Str{suffix} <> desc <> Nil{}} <> tail:
      Arm{wire, name ++ "As" ++ suffix, C.codec(desc)} <> arms(tail, name)
    case _: []

def field(arm: Arm) -> String:
  Arm{_, variant, C.Codec{kind, _, _}} = arm
  "  " ++ variant ++ "{value: " ++ kind ++ "}"

def write_case(arm: Arm) -> String:
  Arm{_, variant, C.Codec{_, write, _}} = arm
  "    case " ++ variant ++ "{v}: (" ++ write ++ ")(v)"

def decoded(name: String, variant: String, kind: String, read: String, value: String) -> String:
  "Result.map(&2, &2, String, " ++ kind ++ ", " ++ name ++ ", x => " ++ variant ++ "{x}, " ++ read ++ "(" ++ value ++ "))"

def wire_case(arm: Arm, name: String) -> String:
  Arm{+wire, variant, C.Codec{kind, _, read}} = arm
  +pattern = "Json." ++ wire ++ Text.choose(String, String.eq(wire, "Null"), "{}", "{v}")
  "    case " ++ pattern ++ ": " ++ decoded(name, variant, kind, read, pattern)

type Choice is Data:
  Choice{definitions: List<&2, Json.Json>, call: String}

def choose(next_choice: Choice, wire: String, variant: String, kind: String, read: String, +name: String, +index: U32) -> Choice:
  Choice{defs, next} = next_choice
  +step = Text.choose(String, U32.is_eq(index, 0), "choose_", "choose_case_" ++ U32.show(index) ++ "_") ++ name
  body = "def " ++ step ++ "(matches: Bool, +tag: String, value: Json.Json) -> " ++ Routes.result(name) ++ ":\n  match matches:\n    case True{}: " ++ decoded(name, variant, kind, read, "value") ++ "\n    case False{}: " ++ next
  call = step ++ "(String.eq(tag, " ++ Json.quote(wire) ++ "), tag, " ++ Text.choose(String, U32.is_eq(index, 0), "obj", "value") ++ ")"
  Choice{List.append(&2, Json.Json, defs, [C.entry(step, body)]), call}

def tagged(xs: List<&2, Arm>, +name: String, +index: U32) -> Choice:
  match xs:
    case Nil{}: Choice{[], "Fail{\"Unknown JSON discriminator\"}"}
    case Arm{wire, variant, C.Codec{kind, _, read}} <> rest:
      choose(tagged(rest, name, U32.add(index, 1)), wire, variant, kind, read, name, index)

def discriminator(choice: Choice, +label: String, +name: String, read: String) -> List<&2, Json.Json>:
  Choice{defs, call} = choice
  body = "  +obj = value\n  do " ++ Routes.result(name) ++ ":\n    +tag : String <- Contract.required_json(~String, ~Json.string, " ++ label ++ ", Json.field(obj, " ++ label ++ "))\n    " ++ call
  List.append(&2, Json.Json, defs, [C.reader(read, name, body)])

def wire_cases(xs: List<&2, Arm>, +name: String) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case arm <> rest: wire_case(arm, name) <> wire_cases(rest, name)

def decoder(key: Json.Json, +branches: List<&2, Arm>, +name: String, +read: String) -> List<&2, Json.Json>:
  match key:
    case Json.Str{k}:
      discriminator(tagged(branches, name, 0), Json.quote(k), name, read)
    case _:
      cases = wire_cases(branches, name)
      fallback = Text.choose(String, Nat.is_lt(List.length(&2, Arm, branches), 6n), "\n    case _: Fail{\"Unexpected JSON union variant\"}", "")
      [C.reader(read, name, "  match value:\n" ++ String.join(cases, "\n") ++ fallback)]

def build(+name: String, +data: Json.Json) -> C.Code:
  +branches = arms(Doc.items(Doc.get(data, "arms")), name)
  +write = "json_" ++ name
  +read = "read_json_" ++ name
  body = "type " ++ name ++ " is Data:\n" ++ String.join(Doc.map2(~Arm, ~String, ~field, branches), "\n") ++
    "\n\ndef " ++ write ++ "(v: " ++ name ++ ") -> Json.Json:\n  match v:\n" ++ String.join(Doc.map2(~Arm, ~String, ~write_case, branches), "\n")
  C.Code{C.Codec{name, write, read}, [C.entry(write, body)], decoder(Doc.get(data, "key"), branches, name, read)}
