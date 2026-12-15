import Base
import ./Parameters.bend as Params
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Segment is Data:
  Fixed{value: String}
  Variable{name: String}

def segment(+text: String) -> Segment:
  Text.choose(Segment, String.starts_with(text, "{") && String.ends_with(text, "}"),
    Variable{String.take(String.drop(text, 1n), Nat.sub(String.length(text), 2n))}, Fixed{text})

def segments(parts: List<&2, String>) -> List<&2, Segment>:
  match parts:
    case Nil{}: []
    case head <> rest: segment(head) <> segments(rest)

def path_segments(path: String) -> List<&2, Segment>:
  segments(List.drop(&2, String, String.split(path, '/'), 1n))

def lookup(+name: String, captures: List<&2, Params.Parameter>, +index: U32) -> String:
  match captures:
    case Nil{}: ""
    case Params.Parameter{label, _, _, encode, _, _, _, _} <> rest:
      Lex.select(String, String.eq(label, name), _ => "Text.encode(" ++ encode ++ "(" ++ Params.variable(index) ++ "))",
        _ => lookup(name, rest, U32.add(index, 1)))

def expressions(parts: List<&2, Segment>, +captures: List<&2, Params.Parameter>) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case Fixed{part} <> rest: String.quote("/" ++ part) <> expressions(rest, captures)
    case Variable{name} <> rest: "\"/\"" <> lookup(name, captures, 0) <> expressions(rest, captures)

def captures_for(parts: List<&2, Segment>) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case Fixed{value} <> rest: value <> captures_for(rest)
    case Variable{name} <> rest: (":" ++ name) <> captures_for(rest)

def append_parameter(repeated: Bool, required: Bool, kind: String, encoder: String,
                     input: String, label: String, variable: String) -> String:
  match repeated required:
    case True{} True{}:
      "Url.append_values(~" ++ kind ++ ", ~" ++ encoder ++ ", " ++ input ++ ", " ++ label ++ ", " ++ variable ++ ")"
    case True{} False{}:
      "Url.optional_values(~" ++ kind ++ ", ~" ++ encoder ++ ", " ++ input ++ ", " ++ label ++ ", " ++ variable ++ ")"
    case False{} True{}:
      "Url.append(" ++ input ++ ", " ++ label ++ ", " ++ encoder ++ "(" ++ variable ++ "))"
    case False{} False{}:
      "Url.optional(" ++ kind ++ ", " ++ encoder ++ ", " ++ input ++ ", " ++ label ++ ", " ++ variable ++ ")"

def query_body(parameters: List<&2, Params.Parameter>, +index: U32, current: String, call: String) -> String:
  match parameters:
    case Nil{}: "  " ++ call ++ " ++ " ++ current
    case Params.Parameter{label, _, kind, encoder, _, required, repeated, _} <> rest:
      +next = "q" ++ U32.show(index)
      "  " ++ next ++ " = " ++ append_parameter(repeated, required, kind, encoder, current,
        String.quote(label), Params.variable(index)) ++ "\n" ++ query_body(rest, U32.add(index, 1), next, call)

def url_body(query: List<&2, Params.Parameter>, count: Nat, call: String) -> String:
  match query:
    case Nil{}: "  " ++ call
    case _: query_body(query, U32.from_nat(count), "\"\"", call)

def urls(+symbol: String, path: String, +captures: List<&2, Params.Parameter>, +query: List<&2, Params.Parameter>) -> String:
  +count = List.length(&2, Params.Parameter, captures)
  "def path_" ++ symbol ++ "(" ++ String.join(Params.declaration(captures, 0), ", ") ++ ") -> String:\n  " ++
  String.join(expressions(path_segments(path), captures), " ++ ") ++ "\n\n" ++
  "def url_" ++ symbol ++ "(" ++ String.join(Params.declaration(List.append(&2, Params.Parameter, captures, query), 0), ", ") ++
  ") -> String:\n" ++ url_body(query, count, "path_" ++ symbol ++ "(" ++ String.join(Params.arguments(count, 0), ", ") ++ ")")

def uppercase_first(name: String) -> String:
  match name:
    case SNil{}: ""
    case SCon{head, rest}: SCon{Char.to_upper(head), rest}

def record_type(operation: String, suffix: String) -> String:
  uppercase_first(operation) ++ suffix

def result(name: String) -> String:
  "Result<&2, &2, String, " ++ name ++ ">"

def known(closed: Bool, parameters: List<&2, Params.Parameter>) -> String:
  match closed:
    case False{}: ""
    case True{}: "    checked : Unit <- Url.known(fields, [" ++ String.join("\"_csrf\"" <> Params.labels(parameters), ", ") ++ "])\n"

def read_value(required: Bool, +kind: String, decoder: String, label: String, value: String) -> String:
  match required:
    case True{}: "Url.required(" ++ kind ++ ", " ++ decoder ++ ", " ++ label ++ ", " ++ value ++ ")"
    case False{}: "Url.read_optional(" ++ kind ++ ", " ++ decoder ++ ", " ++ value ++ ")"

def read_values(required: Bool, kind: String, label: String, value: String) -> String:
  match required:
    case True{}: "Url.require_values(~" ++ kind ++ ", " ++ label ++ ", " ++ value ++ ")"
    case False{}: "Done{Url.present_values(~" ++ kind ++ ", " ++ value ++ ")}"

def read_field(repeated: Bool, +required: Bool, +kind: String, +decoder: String, +label: String,
               +variable: String, +value: String) -> String:
  match repeated:
    case True{}:
      "    " ++ value ++ " : List<&2, " ++ kind ++ "> <- Url.collect_values(~" ++ kind ++ ", ~" ++ decoder ++ ", " ++ label ++ ", fields)\n" ++
      "    " ++ variable ++ " : " ++ Params.type_for(kind, required, True{}) ++ " <- " ++ read_values(required, kind, label, value) ++ "\n"
    case False{}:
      "    " ++ value ++ " : Maybe<&2, String> <- Url.unique(fields, " ++ label ++ ")\n" ++
      "    " ++ variable ++ " : " ++ Params.type_for(kind, required, False{}) ++ " <- " ++ read_value(required, kind, decoder, label, value) ++ "\n"

def readers(parameters: List<&2, Params.Parameter>, +index: U32, +headers: Bool) -> String:
  match parameters:
    case Nil{}: ""
    case Params.Parameter{+label, _, kind, _, decoder, required, repeated, _} <> rest:
      read_field(repeated, required, kind, decoder, String.quote(Text.choose(String, headers, String.to_lower(label), label)),
        Params.variable(index), "v" ++ U32.show(index)) ++ readers(rest, U32.add(index, 1), headers)

# Only a single empty optional password means "unchanged". Keep duplicate
# values intact so the normal single-value decoder can reject them.
def posted(params: List<&2, Params.Parameter>, +name: String, input: String) -> String:
  match params:
    case Nil{}: input
    case Params.Parameter{key, _, _, _, _, _, _, True{}} <> rest:
      posted(rest, name, "omit_blank_" ++ name ++ "(" ++ input ++ ", " ++ String.quote(key) ++ ")")
    case _ <> rest: posted(rest, name, input)

def blank_helper(input: String, name: String) -> String:
  match input:
    case "input": ""
    case _:
      "def omit_blank_" ++ name ++ "(+fields: List<&2,Text.Field>, +key: String) -> List<&2,Text.Field>:\n" ++
      "  +values = Form.raw(fields,key)\n" ++
      "  blank = Nat.is_eq(List.length(&2,String,values),1n) && String.is_empty(String.join(values,\"\"))\n" ++
      "  Text.choose(List<&2,Text.Field>,blank,Form.without_fields(fields,[key]),fields)\n\n"

def record(+name: String, +parameters: List<&2, Params.Parameter>, closed: Bool, headers: Bool) -> String:
  +kind = result(name)
  +input = posted(parameters, name, "input")
  blank_helper(input, name) ++ "type " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ String.join(Params.fields(parameters), ", ") ++ "}\n\n" ++
  "def decode_" ++ name ++ "(input: List<&2, Text.Field>) -> " ++ kind ++ ":\n  +fields = " ++ input ++ "\n  do " ++ kind ++ ":\n" ++
  known(closed, parameters) ++ readers(parameters, 0, headers) ++
  "    return " ++ name ++ "{" ++ String.join(Params.arguments(List.length(&2, Params.Parameter, parameters), 0), ", ") ++ "}"

def field_cases(params: List<&2, Params.Parameter>, +name: String, +branches: Bool) -> List<&2, String>:
  match params:
    case Nil{}: []
    case Params.Parameter{label, member, _, _, _, _, _, _} <> rest:
      +tag = name ++ uppercase_first(member) ++ "{}"
      Text.choose(String, branches, "    case " ++ tag ++ ": Form.FieldError{" ++ String.quote(label) ++ ", message}", "  " ++ tag) <>
        field_cases(rest, name, branches)

def field_checks(params: List<&2, Params.Parameter>, +form: String) -> List<&2,String>:
  match params:
    case Nil{}: []
    case Params.Parameter{+label,_,+kind,_,+decoder,+required,+repeated, _} <> rest:
      +item = Params.type_for(kind,required,repeated)
      +key = String.quote(label)
      +result = result(item)
      +reader = read_field(repeated,required,kind,decoder,key,"field_value","raw")
      ("Form.check_field(~" ++ form ++ ",~" ++ item ++ "," ++ key ++ ",do " ++ result ++ ":\n" ++ reader ++ "    return field_value)") <> field_checks(rest,form)

def form_record(+name: String, +params: List<&2, Params.Parameter>, +closed: Bool) -> String:
  +unknown = Text.choose(List<&2,String>,closed,["Form.check_field(~" ++ name ++ ",~Unit,\"\",Url.known(fields, [" ++ String.join("\"_csrf\"" <> Params.labels(params), ", ") ++ "]))"],[])
  +base = record(name, params, closed, False{}) ++ "\n\ndef inspect_" ++ name ++ "(input: List<&2,Text.Field>) -> List<&2,Form.FieldError<" ++ name ++ ">>:\n  +fields = " ++ posted(params,name,"input") ++ "\n  List.concat(&2,Form.FieldError<" ++ name ++ ">,[" ++ String.join(List.append(&2,String,unknown,field_checks(params,name)),", ") ++ "])"
  +kind = name ++ "Field"
  Text.choose(String, List.is_empty(&2, Params.Parameter, params), base, base ++ "\n\ntype " ++ kind ++ " is Data:\n" ++
    String.join(field_cases(params, kind, False{}), "\n") ++
    "\n\ndef error_" ++ name ++ "(field: " ++ kind ++ ", +message: String) -> Form.FieldError<" ++ name ++ ">:\n  match field:\n" ++
    String.join(field_cases(params, kind, True{}), "\n"))

def encode_fields(parameters: List<&2, Params.Parameter>, +index: U32) -> List<&2, String>:
  match parameters:
    case Nil{}: []
    case Params.Parameter{label, _, _, encoder, _, _, _, _} <> tail:
      ("Text.Field{" ++ String.quote(label) ++ ", " ++ encoder ++ "(" ++ Params.variable(index) ++ ")}") <>
      encode_fields(tail, U32.add(index, 1))

def capture_encoder(+kind: String, +captures: List<&2, Params.Parameter>) -> String:
  "def encode_" ++ kind ++ "(value: " ++ kind ++ ") -> List<&2, Text.Field>:\n  " ++ kind ++ "{" ++
  String.join(Params.arguments(List.length(&2, Params.Parameter, captures), 0), ", ") ++ "} = value\n  [" ++
  String.join(encode_fields(captures, 0), ", ") ++ "]"

def route_header(symbol: String, kind: String) -> String:
  "def route_" ++ symbol ++ "() -> Route.Route<" ++ kind ++ ">:\n  "

# A directory can match even when the remaining path does not. Reuse the
# operation's parameter codec without requiring values for its descendants.
def capture_readers(+symbol: String, params: List<&2, Params.Parameter>) -> String:
  match params:
    case Nil{}: ""
    case Params.Parameter{+label, _, +kind, _, decoder, +required, +repeated, _} <> rest:
      +name = "capture_" ++ symbol ++ "_" ++ Names.escape_name(label)
      +item = Params.type_for(kind, required, repeated)
      +next = "next: " ++ item ++ " -> Maybe<&1, A>"
      +out : String = ") -> Maybe<&1, A>:\n"
      "def " ++ name ++ "_result(-A: Type, value: " ++ result(item) ++ ", " ++ next ++ out ++
        "  match value:\n    case Fail{_}: None{}\n    case Done{v}: next(v)\n\n" ++
      "def " ++ name ++ "(-A: Type, fields: List<&2, Text.Field>, " ++ next ++ out ++
        "  " ++ name ++ "_result(A, do " ++ result(item) ++ ":\n" ++
        read_field(repeated, required, kind, decoder, String.quote(label), "v", "raw") ++
        "    return v, next)\n\n" ++ capture_readers(symbol, rest)

def route(+symbol: String, method: String, path: String, +captures: List<&2, Params.Parameter>) -> String:
  match captures:
    case Nil{}: route_header(symbol, "Unit") ++ "Route.static(" ++ String.quote(method) ++ ", " ++ String.quote(path) ++ ")"
    case _:
      +kind = record_type(symbol, "Path")
      capture_readers(uppercase_first(symbol), captures) ++ record(kind, captures, False{}, False{}) ++ "\n\n" ++ capture_encoder(kind, captures) ++ "\n\n" ++
      route_header(symbol, kind) ++ "Route.Route{" ++ String.quote(method) ++ ", " ++
      String.quote("/" ++ String.join(captures_for(path_segments(path)), "/")) ++ ", decode_" ++ kind ++ ", encode_" ++ kind ++ "}"

def record_if_present(parameters: List<&2, Params.Parameter>, name: String, headers: Bool) -> String:
  match parameters:
    case Nil{}: ""
    case _: "\n\n" ++ record(name, parameters, False{}, headers)

def body(form: Maybe<&2, List<&2, Params.Parameter>>, name: String, closed: Bool, predeclared: Bool) -> String:
  match form predeclared:
    case Some{parameters} False{}: "\n\n" ++ form_record(name, parameters, closed)
    case _ _: ""

def routes(+symbol: String, method: String, path: String, captures: List<&2, Params.Parameter>,
           queries: List<&2, Params.Parameter>, headers: List<&2, Params.Parameter>,
           form: Maybe<&2, List<&2, Params.Parameter>>, closed: Bool, predeclared: Bool) -> String:
  route(symbol, method, path, captures) ++
  record_if_present(queries, record_type(symbol, "Query"), False{}) ++
  record_if_present(headers, record_type(symbol, "RequestHeaders"), True{}) ++
  body(form, record_type(symbol, "Body"), closed, predeclared)
