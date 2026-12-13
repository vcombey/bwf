import Base
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Text.bend as Text

def attributes(fields: List<&2, Text.Field>, +indent: String) -> Html.Html:
  match fields:
    case Nil{}: <></>
    case Text.Field{+name, value} <> rest:
      space = Text.choose(String, String.starts_with(name, "hx-"), "\n" ++ indent ++ "  ", " ")
      <>{space}<span class="code-key">{name}</span>{"="}<span class="code-string">{"\"" ++ Html.escape(value) ++ "\""}</span>{attributes(rest, indent)}</>

def starts_with_element(items: List<&2, Html.Html>) -> Bool:
  match items:
    case Html.Element{_, _, _} <> _: True{}
    case _: False{}

def nodes(items: List<&2, Html.Html>, +indent: String) -> Html.Html:
  match items:
    case Nil{}: <></>
    case Html.Element{+tag, fields, +children} <> rest:
      +line = Text.choose(String, starts_with_element(children), "\n" ++ indent, "")
      before = Text.choose(String, String.is_empty(line), "", line ++ "  ")
      <><span class="code-tag">{"<" ++ tag}</span>{attributes(fields, indent)}<span class="code-tag">{">"}</span>{before}{nodes(children, indent ++ "  ")}{line}<span class="code-tag">{"</" ++ tag ++ ">"}</span>{nodes(rest, indent)}</>
    case node <> rest: <>{Html.render(node)}{nodes(rest, indent)}</>
