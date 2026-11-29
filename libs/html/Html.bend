import Base
import ../http/Text.bend as Text

type Html is Data:
  Text{value: String}
  Element{tag: String, attrs: List<&2, Text.Field>, children: List<&2, Html>}
  Void{tag: String, attrs: List<&2, Text.Field>}
  Fragment{children: List<&2, Html>}
  Trusted{value: String}

def escape_char(+c: Char) -> String:
  Text.choose(String, Char.is_eq(c, '&'), "&amp;",
    Text.choose(String, Char.is_eq(c, '<'), "&lt;",
      Text.choose(String, Char.is_eq(c, '>'), "&gt;",
        Text.choose(String, Char.is_eq(c, '"'), "&quot;",
          Text.choose(String, Char.is_eq(c, '\''), "&#39;", Char.show(c))))))

def escape_into(s: String, reversed: String) -> String:
  match s:
    case SNil{}: String.reverse(reversed)
    case SCon{c, rest}: escape_into(rest, String.reverse(escape_char(c)) ++ reversed)

def escape(s: String) -> String:
  escape_into(s, "")

def valid_chars(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{+c, rest}:
      (Char.is_alpha(c) || Char.is_digit(c) || String.contains("-_:.", Char.show(c))) && valid_chars(rest)

def valid_name(s: String) -> Bool:
  match s:
    case SNil{}: False{}
    case SCon{c, rest}: valid_chars(SCon{c, rest})

def attrs(xs: List<&2, Text.Field>) -> String:
  match xs:
    case Nil{}: ""
    case Text.Field{+name, value} <> rest:
      Text.choose(String, valid_name(name), " " ++ name ++ "=\"" ++ escape(value) ++ "\"", "") ++ attrs(rest)

# A single structural recursion renders the tree and its sibling list.
def render_all(xs: List<&2, Html>) -> String:
  match xs:
    case Nil{}: ""
    case Text{value} <> rest: escape(value) ++ render_all(rest)
    case Trusted{value} <> rest: value ++ render_all(rest)
    case Fragment{children} <> rest: render_all(children) ++ render_all(rest)
    case Void{+tag, attributes} <> rest:
      Text.choose(String, valid_name(tag), "<" ++ tag ++ attrs(attributes) ++ ">", "") ++ render_all(rest)
    case Element{+tag, attributes, children} <> rest:
      Text.choose(String, valid_name(tag), "<" ++ tag ++ attrs(attributes) ++ ">" ++ render_all(children) ++ "</" ++ tag ++ ">", "") ++ render_all(rest)

def render(html: Html) -> String:
  render_all([html])

def render_document(html: Html) -> String:
  "<!doctype html>" ++ render(html)

def script_defer(url: String) -> Html:
  Element{"script", [Text.Field{"defer", "defer"}, Text.Field{"src", url}], []}

def script_module(url: String) -> Html:
  Element{"script", [Text.Field{"type", "module"}, Text.Field{"src", url}], []}

def page(title: String, body: List<&2, Html>) -> Html:
  Fragment{[Trusted{"<!doctype html>"}, Element{"html", [Text.Field{"lang", "en"}], [
    Element{"head", [], [Void{"meta", [Text.Field{"charset", "utf-8"}]}, Void{"meta", [Text.Field{"name", "viewport"}, Text.Field{"content", "width=device-width, initial-scale=1"}]}, Element{"title", [], [Text{title}]}]},
    Element{"body", [], body}]}]}
