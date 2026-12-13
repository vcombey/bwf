import Base
import ../http/Text.bend as Text

type Html is Data:
  BwfTextNode{value: String}
  Element{tag: String, attrs: List<&2, Text.Field>, children: List<&2, Html>}
  Void{tag: String, attrs: List<&2, Text.Field>}
  Fragment{children: List<&2, Html>}
  Trusted{value: String}

type ControlRule is Data:
  ControlRule{name: String, present: Bool, boolean: Bool, min_chars: String, max_chars: String, minimum: String, maximum: String}

def control_attribute(fields: List<&2,Text.Field>, +key: String) -> Maybe<&2,String>:
  match fields:
    case Nil{}: None{}
    case Text.Field{name,value} <> rest:
      Text.choose(Maybe<&2,String>,String.eq(String.to_lower(name),key),Some{value},control_attribute(rest,key))

def default_attr(+fields: List<&2,Text.Field>, +key: String, +value: String) -> List<&2,Text.Field>:
  Text.choose(List<&2,Text.Field>,String.is_empty(value) || Maybe.is_some(&2,String,control_attribute(fields,key)),
    fields,Text.Field{key,value} <> fields)

def without_length(fields: List<&2,Text.Field>) -> List<&2,Text.Field>:
  match fields:
    case Nil{}: []
    case Text.Field{+name,value} <> rest:
      +tail = without_length(rest)
      Text.choose(List<&2,Text.Field>,String.eq(String.to_lower(name),"maxlength"),tail,Text.Field{name,value} <> tail)

def apply_rule(+tag: String, +fields: List<&2,Text.Field>, +kind: String, boolean: Bool, +lo: String, +hi: String, minimum: String, maximum: String) -> List<&2,Text.Field>:
  +text = String.eq(tag,"textarea") || (String.eq(tag,"input") && List.contains(~String,~String.eq,["text","search","email","url","tel","password"],kind))
  +numeric = String.eq(tag,"input") && (String.eq(kind,"number") || String.eq(kind,"range"))
  +base = Text.choose(List<&2,Text.Field>,numeric,default_attr(default_attr(fields,"min",minimum),"max",maximum),fields)
  +attrs = Text.choose(List<&2,Text.Field>,boolean && String.eq(tag,"input") && String.eq(kind,"checkbox"),default_attr(base,"value","true"),base)
  # HTML counts UTF-16 units. The pattern counts code points, even without JavaScript.
  +bounded = text && Bool.not(String.is_empty(hi))
  +lengths = Text.choose(List<&2,Text.Field>,bounded,default_attr(without_length(attrs),"maxlength",
    Nat.show(Nat.mul(2n,Maybe.default(&2,Nat,Nat.read(hi),0n)))),attrs)
  +pattern = "[\\s\\S]{" ++ Text.choose(String,String.is_empty(lo),"0",lo) ++ "," ++ hi ++ "}"
  Text.choose(List<&2,Text.Field>,text && String.eq(tag,"input") && (bounded || Bool.not(String.is_empty(lo))),
    default_attr(lengths,"pattern",pattern),lengths)

def control_rules(rules: List<&2,ControlRule>, +name: String, +tag: String, +fields: List<&2,Text.Field>) -> List<&2,Text.Field>:
  match rules:
    case Nil{}: fields
    case ControlRule{key,present,boolean,+lo,hi,minimum,maximum} <> rest:
      required = present && Bool.not(String.is_empty(lo) || String.eq(lo,"0")) && (String.eq(tag,"textarea") || String.eq(tag,"input"))
      attrs = Text.choose(List<&2,Text.Field>,required,default_attr(fields,"required","required"),fields)
      Text.choose(List<&2,Text.Field>,String.eq(key,name),apply_rule(tag,attrs,String.to_lower(Text.value_or(control_attribute(fields,"type"),"text")),boolean,lo,hi,minimum,maximum),control_rules(rest,name,tag,fields))

def form_attrs(+rules: List<&2,ControlRule>, +owner: String, +tag: String, +fields: List<&2,Text.Field>) -> List<&2,Text.Field>:
  +name = Text.value_or(control_attribute(fields,"name"),"")
  Text.choose(List<&2,Text.Field>,String.eq(Text.value_or(control_attribute(fields,"form"),owner),owner) && Bool.not(String.is_empty(name)),
    control_rules(rules,name,String.to_lower(tag),fields),fields)

def form_controls(nodes: List<&2,Html>, +rules: List<&2,ControlRule>, +owner: String) -> List<&2,Html>:
  match nodes:
    case Nil{}: []
    case Void{+tag,fields} <> rest: Void{tag,form_attrs(rules,owner,tag,fields)} <> form_controls(rest,rules,owner)
    case Element{+tag,fields,children} <> rest:
      Element{tag,form_attrs(rules,owner,tag,fields),form_controls(children,rules,owner)} <> form_controls(rest,rules,owner)
    case Fragment{children} <> rest: Fragment{form_controls(children,rules,owner)} <> form_controls(rest,rules,owner)
    case node <> rest: node <> form_controls(rest,rules,owner)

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
    case BwfTextNode{value} <> rest: escape(value) ++ render_all(rest)
    case Trusted{value} <> rest: value ++ render_all(rest)
    case Fragment{children} <> rest: render_all(children) ++ render_all(rest)
    case Void{+tag, attributes} <> rest:
      Text.choose(String, valid_name(tag), "<" ++ tag ++ attrs(attributes) ++ ">", "") ++ render_all(rest)
    case Element{+tag, attributes, children} <> rest:
      Text.choose(String, valid_name(tag), "<" ++ tag ++ attrs(attributes) ++ ">" ++ render_all(children) ++ "</" ++ tag ++ ">", "") ++ render_all(rest)

def render(html: Html) -> String:
  render_all([html])

def flatten(nodes: List<&2, Html>) -> List<&2, Html>:
  match nodes:
    case Nil{}: []
    case Fragment{children} <> rest: List.append(&2, Html, flatten(children), flatten(rest))
    case node <> rest: node <> flatten(rest)

def doctype() -> String:
  "<!doctype html>"

def document_nodes(nodes: List<&2, Html>) -> List<&2, Html>:
  match nodes:
    case Nil{}: []
    case Trusted{+text} <> rest:
      +tail = document_nodes(rest)
      Text.choose(List<&2, Html>, String.eq(String.to_lower(String.trim(text)), doctype()), tail, Trusted{text} <> tail)
    case BwfTextNode{+text} <> rest:
      +tail = document_nodes(rest)
      Text.choose(List<&2, Html>, String.is_empty(String.trim(text)), tail, BwfTextNode{text} <> tail)
    case node <> rest: node <> document_nodes(rest)

def document(html: Html) -> Html:
  Fragment{Trusted{doctype()} <> document_nodes(flatten([html]))}

def render_document(html: Html) -> String:
  render(document(html))

def split_head(nodes: List<&2, Html>, head: List<&2, Html>, body: List<&2, Html>) -> List<&2, Html> & List<&2, Html>:
  match nodes:
    case Nil{}: (List.reverse(&2, Html, head), List.reverse(&2, Html, body))
    case Element{"head", _, children} <> rest: split_head(rest, Fragment{children} <> head, body)
    case node <> rest: split_head(rest, head, node <> body)

def head_node(node: Html, +is_title: Bool, tail: Bool & List<&2, Html>) -> Bool & List<&2, Html>:
  (+has_title, +nodes) = tail
  (is_title || has_title, Text.choose(List<&2, Html>, is_title && has_title, nodes, node <> nodes))

def head_contents(nodes: List<&2, Html>) -> Bool & List<&2, Html>:
  match nodes:
    case Nil{}: (False{}, [])
    case Element{+tag, attributes, children} <> rest:
      head_node(Element{tag, attributes, children}, String.eq(String.to_lower(tag), "title"), head_contents(rest))
    case node <> rest: head_node(node, False{}, head_contents(rest))

def head_element(attributes: List<&2, Text.Field>, nodes: List<&2, Html>) -> Html:
  Element{"head", attributes, Pair.snd(Bool, List<&2, Html>, head_contents(flatten(nodes)))}

def insert_head(additions: List<&2, Html>, nodes: List<&2, Html>, before: List<&2, Html>) -> List<&2, Html>:
  match nodes:
    case Nil{}: head_element([], additions) <> List.reverse(&2, Html, before)
    case Element{"head", attributes, children} <> rest:
      List.append(&2, Html, List.reverse(&2, Html, before), head_element(attributes, List.append(&2, Html, children, additions)) <> rest)
    case node <> rest: insert_head(additions, rest, node <> before)

def merge_document_head(additions: List<&2, Html>, nodes: List<&2, Html>) -> List<&2, Html>:
  match nodes:
    case Nil{}: []
    case Element{"html", attributes, children} <> rest: Element{"html", attributes, insert_head(additions, flatten(children), [])} <> rest
    case node <> rest: node <> merge_document_head(additions, rest)

def composed(layout: Html -> Html, view: Html, parts: List<&2, Html> & List<&2, Html>) -> Html:
  match parts:
    case (Nil{}, _): layout(view)
    case (head, body): Fragment{merge_document_head(head, flatten([layout(Fragment{body})]))}

def document_root(nodes: List<&2, Html>) -> Bool:
  match nodes:
    case Element{tag, _, _} <> Nil{}: String.eq(String.to_lower(tag), "html")
    case _: False{}

def page_view(standalone: Bool, layout: Html -> Html, +view: Html) -> Html:
  match standalone:
    case True{}: view
    case False{}: composed(layout, view, split_head(flatten([view]), [], []))

def apply_layout(layout: Html -> Html, +view: Html) -> Html:
  page_view(document_root(document_nodes(flatten([view]))), layout, view)

def without_head(view: Html, parts: List<&2, Html> & List<&2, Html>) -> Html:
  match parts:
    case (Nil{}, _): view
    case (_, body): Fragment{body}

def fragment_body(+view: Html) -> Html:
  without_head(view, split_head(flatten([view]), [], []))

def script_defer(url: String) -> Html:
  Element{"script", [Text.Field{"defer", "defer"}, Text.Field{"src", url}], []}

def script_module(url: String) -> Html:
  Element{"script", [Text.Field{"type", "module"}, Text.Field{"src", url}], []}

def page(title: String, body: List<&2, Html>) -> Html:
  Fragment{[Trusted{doctype()}, Element{"html", [Text.Field{"lang", "en"}], [
    Element{"head", [], [Void{"meta", [Text.Field{"charset", "utf-8"}]}, Void{"meta", [Text.Field{"name", "viewport"}, Text.Field{"content", "width=device-width, initial-scale=1"}]}, Element{"title", [], [BwfTextNode{title}]}]},
    Element{"body", [], body}]}]}
