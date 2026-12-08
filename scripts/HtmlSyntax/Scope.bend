import Base
import ./Parser.bend as P
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def offset(value: Json.Json) -> Nat:
  match value:
    case Json.Number{number}: Maybe.default(&2, Nat, Nat.read(number), 0n)
    case _: 0n

def closing(value: Maybe<&2, Lex.Cursor>) -> Bool:
  match value:
    case None{}: False{}
    case Some{pos}: String.eq(Lex.text(pos), ")")

def wrapped(+value: String) -> Bool:
  String.starts_with(value, "(") && closing(Lex.balanced("(", ")", 1n, Lex.Cursor{String.drop(value, 1n), 1n}))

@unsafe
def unwrap(+value: String) -> String:
  Lex.select(String, wrapped(value), _ =>
    unwrap(String.trim(String.take(String.drop(value, 1n), Nat.sub(String.length(value), 2n)))), _ => value)

def call_name(word: String & Lex.Cursor) -> String:
  (key, end) = word
  Text.choose(String, Lex.begins(Lex.rest(Lex.token(end, Lex.Horizontal{})), "("), key, "")

def callee(value: String) -> String:
  call_name(Lex.token(Lex.Cursor{value, 0n}, Lex.Qualified{}))

def called(+value: String, +vars: List<&2, Text.Field>, funcs: List<&2, Json.Json>) -> Bool:
  +fn = callee(value)
  +args = String.trim_start(String.drop(value, String.length(fn)))
  Lex.select(Bool, Bool.not(String.is_empty(fn)),
    _ => Bool.not(Maybe.is_some(&2, String, Text.lookup(vars,fn))) && Doc.contains(funcs,fn) && wrapped(args),
    _ => String.starts_with(value, "<>") || String.starts_with(value, "Html.Element{") ||
      String.starts_with(value, "Html.Void{") || String.starts_with(value, "Html.Fragment{") ||
      (String.starts_with(value,"<") && P.name_follows(String.drop(value,1n))))

def expression(text: String, +vars: List<&2, Text.Field>, funcs: List<&2, Json.Json>) -> Bool:
  +value = unwrap(String.trim(text))
  String.starts_with(Text.value_or(Text.lookup(vars,value),""),"html") || called(value,vars,funcs)

def flag(html: Bool) -> String:
  Text.choose(String, html,"html","text")

def params(items: List<&2, Json.Json>) -> List<&2, Text.Field>:
  match items:
    case Nil{}: []
    case Json.Arr{Json.Str{name} <> Json.Boolean{is_html} <> Nil{}} <> rest: Text.Field{name, flag(is_html)} <> params(rest)
    case _ <> rest: params(rest)

def component(+value: String, +vars: List<&2,Text.Field>, +funcs: List<&2,Json.Json>) -> String:
  +text = unwrap(String.trim(value))
  +fn = callee(text)
  Text.choose(String, Doc.contains(funcs,fn),fn,String.drop(Text.value_or(Text.lookup(vars,text),""),5n))

def bound_type(+rhs: String, +vars: List<&2,Text.Field>, +funcs: List<&2,Json.Json>) -> String:
  +fn = component(rhs,vars,funcs)
  Text.choose(String,String.is_empty(fn),flag(expression(rhs,vars,funcs)),"html:" ++ fn)

def binding(parts: String & Lex.Cursor, +vars: List<&2, Text.Field>, funcs: List<&2, Json.Json>) -> Maybe<&2, Text.Field>:
  (+name, tail) = parts
  +after = Lex.text(Lex.rest(Lex.token(tail, Lex.Horizontal{})))
  +ok = Bool.not(String.is_empty(name)) && String.starts_with(after,"=") && Bool.not(String.starts_with(after,"==")) &&
    Bool.not(String.is_empty(String.trim(String.drop(after,1n))))
  Lex.select(Maybe<&2, Text.Field>, ok, _ => Some{Text.Field{name, bound_type(String.drop(after,1n),vars,funcs)}}, _ => None{})

def bound(value: Maybe<&2, Text.Field>, +vars: List<&2, Text.Field>, next: List<&2, Text.Field> -> List<&2, Text.Field>) -> List<&2, Text.Field>:
  match value:
    case None{}: vars
    case Some{entry}: next(entry <> vars)

def locals(lines: List<&2, String>, +vars: List<&2, Text.Field>, +funcs: List<&2, Json.Json>) -> List<&2, Text.Field>:
  match lines:
    case Nil{}: vars
    case line <> +rest:
      +text = String.trim(line)
      +lhs = Text.choose(String, String.starts_with(text,"+"), String.drop(text,1n), text)
      Lex.select(List<&2, Text.Field>, String.is_empty(text) || String.starts_with(text,"#"),
        _ => locals(rest,vars,funcs), _ => bound(binding(Lex.token(Lex.Cursor{lhs,0n},Lex.Qualified{}),vars,funcs),
          vars, next => locals(rest,next,funcs)))

def variables(scopes: List<&2, Json.Json>, +pos: Nat, +source: String, +funcs: List<&2, Json.Json>) -> List<&2, Text.Field>:
  match scopes:
    case Json.Arr{start <> end <> Json.Arr{bindings} <> Nil{}} <> rest:
      +at = offset(end)
      Lex.select(List<&2, Text.Field>, Nat.is_le(offset(start),pos),
        _ => locals(List.drop(&2,String,String.lines(String.take(String.drop(source, at), Nat.sub(pos,at))),1n), params(bindings), funcs),
        _ => variables(rest,pos,source,funcs))
    case _: []
