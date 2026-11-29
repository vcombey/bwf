import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

type Tokens is Data:
  Tokens{head: String, tail: List<&2, String>}
  End{}

type Rewrite is Data:
  Replace{sql: String, tail: List<&2, String>}
  NoMatch{}

def insignificant(+token: String) -> Bool:
  String.is_empty(String.trim(token)) || String.starts_with(token, "--") || String.starts_with(token, "/*")

def next(tokens: List<&2, String>) -> Tokens:
  match tokens:
    case Nil{}: End{}
    case +head <> +tail:
      Lex.select(Tokens, insignificant(head), _ => next(tail), _ => Tokens{head, tail})

def enabled(setting: Maybe<&2, Bool>) -> Bool:
  match setting:
    case None{}: False{}
    case Some{present}: present

def array_parameter(parsed: Result<&2, &2, String, U32>, flags: List<&2, Bool>) -> Bool:
  match parsed:
    case Fail{_}: False{}
    case Done{+index}:
      U32.is_gt(index, 0) && enabled(List.get(&2, Bool, flags, U32.to_nat(U32.sub(index, 1))))

def placeholder(text: String, flags: List<&2, Bool>) -> Bool:
  match text:
    case SCon{'$', number}: array_parameter(Url.parse_u32(number), flags)
    case _: False{}

def replace(operator: String, +parameter: String, after: Tokens, flags: List<&2, Bool>) -> Rewrite:
  match after:
    case Tokens{")", tail}:
      Text.choose(Rewrite, placeholder(parameter, flags), Replace{operator ++ "(" ++ parameter ++ ")", tail}, NoMatch{})
    case _: NoMatch{}

def operand(parameter: Tokens, operator: String, flags: List<&2, Bool>) -> Rewrite:
  match parameter:
    case Tokens{token, tail}: replace(operator, token, next(tail), flags)
    case End{}: NoMatch{}

def in_list(opening: Tokens, operator: String, flags: List<&2, Bool>) -> Rewrite:
  match opening:
    case Tokens{"(", tail}: operand(next(tail), operator, flags)
    case _: NoMatch{}

def not_in(following: Tokens, flags: List<&2, Bool>) -> Rewrite:
  match following:
    case Tokens{word, tail}:
      Lex.select(Rewrite, String.eq(String.to_lower(word), "in"), _ => in_list(next(tail), "<> ALL", flags), _ => NoMatch{})
    case End{}: NoMatch{}

def match_token(+head: String, +tail: List<&2, String>, +flags: List<&2, Bool>) -> Rewrite:
  +word = String.to_lower(head)
  Lex.select(Rewrite, String.eq(word, "in"), _ => in_list(next(tail), "= ANY", flags),
    _ => Lex.select(Rewrite, String.eq(word, "not"), _ => not_in(next(tail), flags), _ => NoMatch{}))

@unsafe
def rewrite(tokens: List<&2, String>, +flags: List<&2, Bool>) -> String:
  match tokens:
    case Nil{}: ""
    case +head <> +tail: apply(match_token(head, tail, flags), head, tail, flags)

def apply(replacement: Rewrite, head: String, tail: List<&2, String>, flags: List<&2, Bool>) -> String:
  match replacement:
    case NoMatch{}: head ++ rewrite(tail, flags)
    case Replace{sql, remaining}: sql ++ rewrite(remaining, flags)
