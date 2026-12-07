import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/html/Html.bend as Html
import ./Session.bend as Session
import ./Crypto.bend as Crypto

def validate(session: Session.Session, request: Http.Request, fields: List<&2, Text.Field>) -> IO(Bool):
  +submitted = Text.value_or(Text.lookup(fields, "_csrf"), Text.value_or(Http.header(request, "x-csrf-token"), ""))
  Crypto.equal(Session.csrf_token(session), submitted)

def attribute(+name: String, fields: List<&2, Text.Field>) -> Maybe<&2, String>:
  match fields:
    case Nil{}: None{}
    case Text.Field{key, value} <> rest:
      Text.choose(Maybe<&2, String>, String.eq(String.to_lower(key), name), Some{value}, attribute(name, rest))

def local_target(+url: String) -> Bool:
  String.is_empty(url) || (String.starts_with(url, "/") && Bool.not(
    String.starts_with(url, "//") || String.contains(url, "\\") || String.contains(url, "\r") ||
    String.contains(url, "\n") || String.contains(url, "\t") || String.contains(url, "\0")))

def safe_target(value: Maybe<&2, String>) -> Bool:
  match value:
    case None{}: True{}
    case Some{url}: local_target(url)

def safe_method(value: Maybe<&2, String>) -> Bool:
  match value:
    case None{}: True{}
    case Some{method}: String.eq(String.to_lower(method), "post")

def safe_attributes(+tag: String, +fields: List<&2, Text.Field>) -> Bool:
  safe_target(attribute("formaction", fields)) && safe_method(attribute("formmethod", fields)) &&
    (Bool.not(String.eq(String.to_lower(tag), "base")) || safe_target(attribute("href", fields)))

# A base URL or an associated submit control can redirect a form outside its tree.
def local_submissions(nodes: List<&2, Html.Html>) -> Bool:
  match nodes:
    case Nil{}: True{}
    case Html.Element{tag, fields, children} <> rest:
      safe_attributes(tag, fields) && local_submissions(children) && local_submissions(rest)
    case Html.Void{tag, fields} <> rest: safe_attributes(tag, fields) && local_submissions(rest)
    case Html.Fragment{children} <> rest: local_submissions(children) && local_submissions(rest)
    case Html.Trusted{value} <> rest:
      +lower = String.to_lower(value)
      Bool.not(String.contains(lower, "<base") || String.contains(lower, "formaction") || String.contains(lower, "formmethod")) && local_submissions(rest)
    case _ <> rest: local_submissions(rest)

def contains_token(nodes: List<&2, Html.Html>) -> Bool:
  match nodes:
    case Nil{}: False{}
    case Html.Void{tag, fields} <> rest:
      (String.eq(String.to_lower(tag), "input") && String.eq(Text.value_or(attribute("name", fields), ""), "_csrf")) || contains_token(rest)
    case Html.Element{tag, fields, children} <> rest: contains_token(children) || contains_token(rest)
    case Html.Fragment{children} <> rest: contains_token(children) || contains_token(rest)
    case _ <> rest: contains_token(rest)

def protected_children(is_form: Bool, +fields: List<&2, Text.Field>, token: String, +children: List<&2, Html.Html>) -> List<&2, Html.Html>:
  match is_form:
    case False{}: children
    case True{}:
      post = String.eq(String.to_lower(Text.value_or(attribute("method", fields), "")), "post")
      add_token = post && safe_target(attribute("action", fields)) && Bool.not(contains_token(children))
      Text.choose(List<&2, Html.Html>, add_token,
        Html.Void{"input", [Text.Field{"type", "hidden"}, Text.Field{"name", "_csrf"}, Text.Field{"value", token}]} <> children,
        children)

def csrf_meta(token: String) -> Html.Html:
  Html.Void{"meta", [Text.Field{"name", "bwf-csrf"}, Text.Field{"content", token}]}

def protect_forms(nodes: List<&2, Html.Html>, +token: String, +inside_form: Bool, +local: Bool) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Element{+tag, +fields, children} <> rest:
      +is_form = String.eq(String.to_lower(tag), "form")
      protected = protect_forms(children, token, inside_form || is_form, local)
      +content = protected_children(local && is_form && Bool.not(inside_form), fields, token, protected)
      Html.Element{tag, fields, Text.choose(List<&2, Html.Html>, String.eq(String.to_lower(tag), "head"), csrf_meta(token) <> content, content)} <> protect_forms(rest, token, inside_form, local)
    case Html.Fragment{children} <> rest:
      Html.Fragment{protect_forms(children, token, inside_form, local)} <> protect_forms(rest, token, inside_form, local)
    case node <> rest: node <> protect_forms(rest, token, inside_form, local)

def protect_page(token: Maybe<&2, String>, +page: Html.Html) -> Html.Html:
  match token:
    case None{}: page
    case Some{value}:
      Html.Fragment{protect_forms([page], value, False{}, local_submissions([page]))}
