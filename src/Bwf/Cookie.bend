import Base
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http

def cookie_pair(parts: String & String) -> Text.Field:
  (name, value) = parts
  Text.Field{name, value}

def entries(parts: List<&2, String>) -> List<&2, Text.Field>:
  match parts:
    case Nil{}: []
    case h <> t: cookie_pair(Text.split_first(String.trim(h), '=')) <> entries(t)

def get(request: Http.Request, name: String) -> Maybe<&2, String>:
  Text.lookup(entries(String.split(Text.value_or(Http.header(request, "cookie"), ""), ';')), name)

def safe(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{+c, rest}: (Char.is_alpha(c) || Char.is_digit(c) || String.contains("-_.~", Char.show(c))) && safe(rest)

def header(name: String, +value: String, secure: Bool, max_age: U32) -> Text.Field:
  Text.Field{"Set-Cookie", name ++ "=" ++ Text.choose(String, safe(value), value, "") ++ "; Path=/; HttpOnly; SameSite=Lax; Max-Age=" ++ U32.show(max_age) ++ Text.choose(String, secure, "; Secure", "")}

def set(name: String, +value: String, secure: Bool, max_age: U32, response: Http.Response) -> Http.Response:
  Http.with_headers([header(name, value, secure, max_age)], response)
