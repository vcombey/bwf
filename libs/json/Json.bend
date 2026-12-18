import Base
import ../http/Text.bend as Text

type Json is Data:
  Null{}
  Boolean{value: Bool}
  Number{lexeme: String}
  Str{value: String}
  Arr{items: List<&2, Json>}
  Obj{fields: List<&2, Sigma<&2, &2, String, _ => Json>>}

def escape_char(+c: Char) -> String:
  match c:
    case '"': "\\\""
    case '\\': "\\\\"
    case '\n': "\\n"
    case '\r': "\\r"
    case '\t': "\\t"
    case Chr{8}: "\\b"
    case Chr{12}: "\\f"
    case _:
      +n = Char.to_u32(c)
      Text.choose(String,U32.is_lt(n,32),"\\u00" ++ String.to_lower(Text.hex(U32.div(n,16)) ++ Text.hex(U32.mod(n,16))),Char.show(c))

def escape(s: String) -> String:
  match s:
    case SNil{}: ""
    case SCon{c, t}: escape_char(c) ++ escape(t)

def quote(s: String) -> String:
  "\"" ++ escape(s) ++ "\""

# Work items avoid mutually recursive object/array renderers.
type Work is Data:
  Value{value: Json}
  Raw{value: String}

def array_work(xs: List<&2, Json>) -> List<&2, Work>:
  match xs:
    case Nil{}: []
    case h <> Nil{}: [Value{h}]
    case h <> t: Value{h} <> Raw{","} <> array_work(t)

def object_work(xs: List<&2, Sigma<&2, &2, String, _ => Json>>) -> List<&2, Work>:
  match xs:
    case Nil{}: []
    case (key, value) <> Nil{}: [Raw{quote(key) ++ ":"}, Value{value}]
    case (key, value) <> rest: Raw{quote(key) ++ ":"} <> Value{value} <> Raw{","} <> object_work(rest)

type Render is Data:
  Rendered{text: String}
  Remainder{work: List<&2,Work>, chunks: List<&2,String>}

def collect(fuel: Nat, work: List<&2, Work>, chunks: List<&2, String>) -> Render:
  match fuel work:
    case _ Nil{}: Rendered{String.join(List.reverse(&2,String,chunks),"")}
    case 0n rest: Remainder{rest,chunks}
    case 1n+f Raw{s} <> rest: collect(f,rest,s <> chunks)
    case 1n+f Value{Null{}} <> rest: collect(f,rest,"null" <> chunks)
    case 1n+f Value{Boolean{b}} <> rest: collect(f,rest,Text.choose(String,b,"true","false") <> chunks)
    case 1n+f Value{Number{n}} <> rest: collect(f,rest,n <> chunks)
    case 1n+f Value{Str{s}} <> rest: collect(f,rest,quote(s) <> chunks)
    case 1n+f Value{Arr{xs}} <> rest: collect(f,List.append(&2,Work,array_work(xs),Raw{"]"} <> rest),"[" <> chunks)
    case 1n+f Value{Obj{xs}} <> rest: collect(f,List.append(&2,Work,object_work(xs),Raw{"}"} <> rest),"{" <> chunks)

def rendered(result: Render) -> Result<&2,&2,String,String>:
  match result:
    case Rendered{text}: Done{text}
    case Remainder{_,_}: Fail{"JSON nesting limit"}

def get(fields: List<&2, Sigma<&2, &2, String, _ => Json>>, +name: String) -> Maybe<&2, Json>:
  match fields:
    case Nil{}: None{}
    case (key, value) <> rest: Text.choose(Maybe<&2, Json>, String.eq(key, name), Some{value}, get(rest, name))

def field(value: Json, name: String) -> Maybe<&2, Json>:
  match value:
    case Obj{fields}: get(fields, name)
    case _: None{}

def string(value: Json) -> Result<&2, &2, String, String>:
  match value:
    case Str{s}: Done{s}
    case _: Fail{"Expected JSON string"}

type Token is Data:
  Punctuation{char: Char}
  StringToken{value: String}
  Atom{value: String}

type LexMode is Data:
  Bare{}
  Quoted{}
  Escape{}
  Unicode{remaining: Nat, code: U32, high: U32}
  HighSlash{high: U32}
  HighU{high: U32}

type Lexer is Data:
  Lexer{mode: LexMode, buffer: String, tokens: List<&2, Token>}

def flush(buffer: String, tokens: List<&2, Token>) -> List<&2, Token>:
  match buffer:
    case SNil{}: tokens
    case SCon{c, rest}: Atom{String.reverse(SCon{c, rest})} <> tokens

def escaped(+c: Char) -> Result<&2, &2, String, Char>:
  Text.choose(Result<&2, &2, String, Char>, String.contains("\"\\/bfnrt", Char.show(c)),
    Done{Text.choose(Char, Char.is_eq(c, 'b'), Chr{8}, Text.choose(Char, Char.is_eq(c, 'f'), Chr{12}, Text.choose(Char, Char.is_eq(c, 'n'), '\n', Text.choose(Char, Char.is_eq(c, 'r'), '\r', Text.choose(Char, Char.is_eq(c, 't'), '\t', c)))))}, Fail{"Invalid JSON escape"})

def escaped_lexer(result: Result<&2, &2, String, Char>, buffer: String, tokens: List<&2, Token>) -> Result<&2, &2, String, Lexer>:
  match result:
    case Fail{e}: Fail{e}
    case Done{c}: Done{Lexer{Quoted{}, SCon{c, buffer}, tokens}}

def scalar_lexer(valid: Bool, code: U32, buffer: String, tokens: List<&2, Token>) -> Result<&2, &2, String, Lexer>:
  match valid:
    case False{}: Fail{"Invalid Unicode surrogate"}
    case True{}: Done{Lexer{Quoted{}, SCon{Chr{code}, buffer}, tokens}}

def unicode_end(+code: U32, +high: U32, +buffer: String, +tokens: List<&2, Token>) -> Result<&2, &2, String, Lexer>:
  Text.choose(Result<&2, &2, String, Lexer>, U32.is_eq(high, 0),
    Text.choose(Result<&2, &2, String, Lexer>, U32.is_ge(code, 55296) && U32.is_le(code, 56319), Done{Lexer{HighSlash{code}, buffer, tokens}}, scalar_lexer(Bool.not(U32.is_ge(code, 55296) && U32.is_le(code, 57343)), code, buffer, tokens)),
    scalar_lexer(U32.is_ge(code, 56320) && U32.is_le(code, 57343), U32.add(65536, U32.add(U32.mul(U32.sub(high, 55296), 1024), U32.sub(code, 56320))), buffer, tokens))

def unicode_digit(remaining: Nat, code: U32, high: U32, c: Char, buffer: String, tokens: List<&2, Token>) -> Result<&2, &2, String, Lexer>:
  match remaining:
    case 0n: Fail{"Invalid Unicode state"}
    case 1n+0n:
      +digit = Text.hex_value(c)
      Text.choose(Result<&2, &2, String, Lexer>, U32.is_lt(digit, 16), unicode_end(U32.add(U32.mul(code, 16), digit), high, buffer, tokens), Fail{"Invalid Unicode escape"})
    case 1n+r:
      +digit = Text.hex_value(c)
      Text.choose(Result<&2, &2, String, Lexer>, U32.is_lt(digit, 16), Done{Lexer{Unicode{r, U32.add(U32.mul(code, 16), digit), high}, buffer, tokens}}, Fail{"Invalid Unicode escape"})

def bare_char(space: Bool, punctuation: Bool, c: Char, buffer: String, tokens: List<&2, Token>) -> Lexer:
  match space punctuation c:
    case True{} _ _: Lexer{Bare{}, "", flush(buffer, tokens)}
    case _ True{} _: Lexer{Bare{}, "", Punctuation{c} <> flush(buffer, tokens)}
    case _ _ '"': Lexer{Quoted{}, "", flush(buffer, tokens)}
    case _ _ _: Lexer{Bare{}, SCon{c, buffer}, tokens}

def quoted_char(+c: Char, buffer: String, tokens: List<&2, Token>) -> Result<&2, &2, String, Lexer>:
  match c:
    case '"': Done{Lexer{Bare{}, "", StringToken{String.reverse(buffer)} <> tokens}}
    case '\\': Done{Lexer{Escape{}, buffer, tokens}}
    case _: Text.choose(Result<&2, &2, String, Lexer>, U32.is_lt(Char.to_u32(c), 32),
      Fail{"Control character in JSON string"}, Done{Lexer{Quoted{}, SCon{c, buffer}, tokens}})

def lex_char(lexer: Lexer, +c: Char) -> Result<&2, &2, String, Lexer>:
  match lexer:
    case Lexer{Bare{}, buffer, tokens}:
      Done{bare_char(String.contains(" \t\n\r", Char.show(c)), String.contains("{}[]:,", Char.show(c)), c, buffer, tokens)}
    case Lexer{Quoted{}, buffer, tokens}: quoted_char(c, buffer, tokens)
    case Lexer{Escape{}, +buffer, +tokens}:
      Text.choose(Result<&2, &2, String, Lexer>, Char.is_eq(c, 'u'), Done{Lexer{Unicode{4n, 0, 0}, buffer, tokens}}, escaped_lexer(escaped(c), buffer, tokens))
    case Lexer{Unicode{n, code, high}, buffer, tokens}: unicode_digit(n, code, high, c, buffer, tokens)
    case Lexer{HighSlash{high}, buffer, tokens}:
      Text.choose(Result<&2, &2, String, Lexer>, Char.is_eq(c, '\\'), Done{Lexer{HighU{high}, buffer, tokens}}, Fail{"Expected low surrogate"})
    case Lexer{HighU{high}, buffer, tokens}:
      Text.choose(Result<&2, &2, String, Lexer>, Char.is_eq(c, 'u'), Done{Lexer{Unicode{4n, 0, high}, buffer, tokens}}, Fail{"Expected low surrogate"})

def lex_end(lexer: Lexer) -> Result<&2, &2, String, List<&2, Token>>:
  match lexer:
    case Lexer{Bare{}, buffer, tokens}: Done{List.reverse(&2, Token, flush(buffer, tokens))}
    case _: Fail{"Unterminated JSON string"}

def lex(s: String, lexer: Lexer) -> Result<&2, &2, String, List<&2, Token>>:
  match s:
    case SNil{}: lex_end(lexer)
    case SCon{c, rest}:
      do Result<&2, &2, String, List<&2, Token>>:
        next : Lexer <- lex_char(lexer, c)
        lex(rest, next)

# JSON number grammar; no float conversion or precision loss.
def number_step(+state: U32, +c: Char) -> U32:
  +digit = Char.is_digit(c)
  Text.choose(U32, U32.is_eq(state, 0), Text.choose(U32, Char.is_eq(c, '-'), 1, Text.choose(U32, Char.is_eq(c, '0'), 2, Text.choose(U32, digit, 3, 99))),
    Text.choose(U32, U32.is_eq(state, 1), Text.choose(U32, Char.is_eq(c, '0'), 2, Text.choose(U32, digit, 3, 99)),
      Text.choose(U32, U32.is_eq(state, 2) || U32.is_eq(state, 3), Text.choose(U32, U32.is_eq(state, 3) && digit, 3, Text.choose(U32, Char.is_eq(c, '.'), 4, Text.choose(U32, Char.is_eq(c, 'e') || Char.is_eq(c, 'E'), 6, 99))),
        Text.choose(U32, U32.is_eq(state, 4), Text.choose(U32, digit, 5, 99),
          Text.choose(U32, U32.is_eq(state, 5), Text.choose(U32, digit, 5, Text.choose(U32, Char.is_eq(c, 'e') || Char.is_eq(c, 'E'), 6, 99)),
            Text.choose(U32, U32.is_eq(state, 6), Text.choose(U32, Char.is_eq(c, '+') || Char.is_eq(c, '-'), 7, Text.choose(U32, digit, 8, 99)),
              Text.choose(U32, U32.is_eq(state, 7) || U32.is_eq(state, 8), Text.choose(U32, digit, 8, 99), 99)))))))

def number_valid(s: String, +state: U32) -> Bool:
  match s:
    case SNil{}: U32.is_eq(state, 2) || U32.is_eq(state, 3) || U32.is_eq(state, 5) || U32.is_eq(state, 8)
    case SCon{c, rest}: number_valid(rest, number_step(state, c))

# Number is public, so hand-built trees must obey the same grammar as parse.
# Walk only JSON nodes, without allocating escaped keys or output chunks.
def valid_numbers(fuel: Nat, pending: List<&2, Json>) -> Bool:
  match fuel pending:
    case _ Nil{}: True{}
    case 0n _: False{}
    case 1n+n Number{value} <> tail: number_valid(value, 0) && valid_numbers(n, tail)
    case 1n+n Arr{xs} <> tail: valid_numbers(n, List.append(&2, Json, xs, tail))
    case 1n+n Obj{(_, value) <> rest} <> tail: valid_numbers(n, value <> Obj{rest} <> tail)
    case 1n+n _ <> tail: valid_numbers(n, tail)

def render_checked(value: Json, valid: Bool) -> Result<&2, &2, String, String>:
  match valid:
    case True{}: rendered(collect(100000n,[Value{value}],[]))
    case False{}: Fail{"Invalid JSON number or oversized tree"}

def render(+value: Json) -> Result<&2, &2, String, String>:
  render_checked(value, valid_numbers(100000n, [value]))

def atom(+s: String) -> Result<&2, &2, String, Json>:
  Text.choose(Result<&2, &2, String, Json>, String.eq(s, "null"), Done{Null{}},
    Text.choose(Result<&2, &2, String, Json>, String.eq(s, "true"), Done{Boolean{True{}}},
      Text.choose(Result<&2, &2, String, Json>, String.eq(s, "false"), Done{Boolean{False{}}},
        Text.choose(Result<&2, &2, String, Json>, number_valid(s, 0), Done{Number{s}}, Fail{"Invalid JSON token"}))))

type Frame is Data:
  Root{}
  Complete{value: Json}
  ArrayFrame{stage: U32, values: List<&2, Json>}
  ObjectFrame{stage: U32, key: String, fields: List<&2, Sigma<&2, &2, String, _ => Json>>}

def push_value(stack: List<&2, Frame>, value: Json) -> Result<&2, &2, String, List<&2, Frame>>:
  match stack:
    case Root{} <> Nil{}: Done{[Complete{value}]}
    case ArrayFrame{+stage, values} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_lt(stage, 2), Done{ArrayFrame{2, value <> values} <> rest}, Fail{"Expected comma"})
    case ObjectFrame{stage, key, fields} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_eq(stage, 3), Done{ObjectFrame{4, "", (key, value) <> fields} <> rest}, Fail{"Expected object key or colon"})
    case _: Fail{"Unexpected JSON value"}

def string_token(stack: List<&2, Frame>, +value: String) -> Result<&2, &2, String, List<&2, Frame>>:
  match stack:
    case ObjectFrame{+stage, +key, +fields} <> +rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_lt(stage, 2), Done{ObjectFrame{2, value, fields} <> rest}, push_value(ObjectFrame{stage, key, fields} <> rest, Str{value}))
    case _: push_value(stack, Str{value})

def punctuation(c: Char, stack: List<&2, Frame>) -> Result<&2, &2, String, List<&2, Frame>>:
  match c stack:
    case '[' _: Done{ArrayFrame{0, []} <> stack}
    case '{' _: Done{ObjectFrame{0, "", []} <> stack}
    case ']' ArrayFrame{+stage, values} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, Bool.not(U32.is_eq(stage, 1)), push_value(rest, Arr{List.reverse(&2, Json, values)}), Fail{"Trailing comma"})
    case '}' ObjectFrame{+stage, key, fields} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_eq(stage, 0) || U32.is_eq(stage, 4), push_value(rest, Obj{List.reverse(&2, Sigma<&2, &2, String, _ => Json>, fields)}), Fail{"Incomplete object"})
    case ',' ArrayFrame{stage, values} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_eq(stage, 2), Done{ArrayFrame{1, values} <> rest}, Fail{"Unexpected comma"})
    case ',' ObjectFrame{stage, key, fields} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_eq(stage, 4), Done{ObjectFrame{1, key, fields} <> rest}, Fail{"Unexpected comma"})
    case ':' ObjectFrame{stage, key, fields} <> rest:
      Text.choose(Result<&2, &2, String, List<&2, Frame>>, U32.is_eq(stage, 2), Done{ObjectFrame{3, key, fields} <> rest}, Fail{"Unexpected colon"})
    case _ _: Fail{"Unexpected punctuation"}

def parse_token(token: Token, stack: List<&2, Frame>) -> Result<&2, &2, String, List<&2, Frame>>:
  match token:
    case Punctuation{c}: punctuation(c, stack)
    case StringToken{s}: string_token(stack, s)
    case Atom{s}:
      do Result<&2, &2, String, List<&2, Frame>>:
        value : Json <- atom(s)
        push_value(stack, value)

def parse_end(stack: List<&2, Frame>) -> Result<&2, &2, String, Json>:
  match stack:
    case Complete{value} <> Nil{}: Done{value}
    case _: Fail{"Incomplete JSON"}

def parse_tokens(tokens: List<&2, Token>, stack: List<&2, Frame>) -> Result<&2, &2, String, Json>:
  match tokens:
    case Nil{}: parse_end(stack)
    case token <> rest:
      do Result<&2, &2, String, Json>:
        next : List<&2, Frame> <- parse_token(token, stack)
        parse_tokens(rest, next)

def parse(s: String) -> Result<&2, &2, String, Json>:
  do Result<&2, &2, String, Json>:
    tokens : List<&2, Token> <- lex(s, Lexer{Bare{}, "", []})
    parse_tokens(tokens, [Root{}])
