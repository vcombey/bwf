import Base
import ./Parser.bend as P
import ./Scope.bend as Scope
import ./Forms.bend as Forms
import ./Urls.bend as Urls
import ./Entities.bend as Entities
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json
import ../../libs/http/Text.bend as Text

type View is Data:
  View{source: String, funcs: List<&2, Json.Json>, scopes: List<&2, Json.Json>, routes: Json.Json, entities: Json.Json, rewrite_urls: Bool}

type Mode is Data:
  Code{begin: Nat, limit: Nat}
  Children{}

type Piece is Data:
  Piece{code: String, calls: List<&2, Json.Json>}

type Fields is Data:
  Fields{attrs: List<&2, Text.Field>, calls: List<&2, Json.Json>}

type Error is Data:
  At{pos: Nat, message: String}

def ResultOf(-A: Data) -> Type:
  Result<&2, &2, Error, A>

def source(view: View) -> String:
  match view:
    case View{text, _, _, _, _, _}: text

def section(+view: View, +begin: Nat, end: Nat) -> String:
  String.take(String.drop(source(view),begin), Nat.sub(end,begin))

def plain(code: String) -> ResultOf(Piece):
  Done{Piece{code,[]}}

def no_urls(view: View) -> View:
  match view:
    case View{text, funcs, scopes, routes, entities, _}: View{text, funcs, scopes, routes, entities, False{}}

def rewritten(result: Urls.ResultOf(String)) -> ResultOf(Piece):
  match result:
    case Done{code}: plain(code)
    case Fail{Urls.At{pos, msg}}: Fail{At{pos, msg}}

def count_newlines(text: String) -> Nat:
  match text:
    case SNil{}: 0n
    case SCon{'\n', rest}: 1n+count_newlines(rest)
    case SCon{_, rest}: count_newlines(rest)

def join(first: Piece, second: Piece, separator: String) -> Piece:
  Piece{+left, calls} = first
  Piece{+right, more} = second
  Piece{left ++ Text.choose(String, String.is_empty(left) || String.is_empty(right), "",separator) ++ right,
    List.append(&2,Json.Json,calls,more)}

def separator(mode: Mode) -> String:
  match mode:
    case Code{_,_}: ""
    case Children{}: ", "

def raw(mode: Mode, +view: View, start: Nat, end: Nat) -> ResultOf(Piece):
  match mode:
    case Children{}: plain("")
    case Code{begin,limit}:
      View{_,_,_,+routes,_,+active} = view
      +from = Nat.max(start,begin)
      +to = Nat.min(end,limit)
      +text = section(view, from, to)
      Lex.select(ResultOf(Piece), active && Nat.is_lt(from, to),
        _ => rewritten(Urls.rewrite(text, from, routes)),
        _ => plain(text))

def text_node(+view: View, start: Nat, end: Nat) -> ResultOf(Piece):
  View{_,_,_,_,entities,_} = view
  +value = section(view,start,end)
  Lex.select(ResultOf(Piece), String.is_empty(String.trim(value)) && String.contains(value,"\n"),
    _ => plain(""), _ => plain("Html.Text{" ++ String.quote(Entities.decode(value,entities)) ++ "}"))

def validated(result: Forms.Checked(Forms.Link), pos: Nat) -> ResultOf(Forms.Link):
  match result:
    case Done{link}: Done{link}
    case Fail{error}: Fail{At{pos,error}}

def field_code(entries: List<&2, Text.Field>, +attr: String, +expression: String) -> List<&2, String>:
  match entries:
    case Nil{}: []
    case Text.Field{+key,value} <> rest:
      ("Text.Field{" ++ String.quote(key) ++ ", " ++ Text.choose(String, String.eq(String.to_lower(key),attr), expression,value) ++ "}") <>
        field_code(rest,attr,expression)

def wrap(mode: Mode, piece: Piece, text: String) -> Piece:
  match mode piece:
    case Children{} element: element
    case Code{_,_} Piece{+code,calls}:
      Piece{"(" ++ code ++ String.repeat("\n",Nat.sub(count_newlines(text),count_newlines(code))) ++ ")", calls}

def wanted(mode: Mode, +start: Nat) -> Bool:
  match mode:
    case Children{}: True{}
    case Code{begin,limit}: Nat.is_ge(start,begin) && Nat.is_lt(start,limit)

def hole(piece: Piece, end: Nat) -> ResultOf(Piece):
  match piece:
    case Piece{+code,calls}: Text.choose(ResultOf(Piece), String.is_empty(String.trim(code)),
      Fail{At{end,"Expected a Bend expression between braces"}}, Done{Piece{"(" ++ code ++ ")",calls}})

def child_expression(piece: Piece, view: View, position: Nat, explicit: Bool, +form: Json.Json) -> Piece:
  Piece{+value,calls} = piece
  View{source,+funcs,scopes,_,_,_} = view
  +html = explicit || Scope.expression(value, Scope.variables(scopes,position,source,funcs),funcs)
  +func = Scope.callee(String.trim_start(String.drop(value,1n)))
  more = Text.choose(List<&2,Json.Json>, html && Doc.exists(form) && Doc.contains(funcs,func),
    [Json.Arr{[Json.Str{func}, form]}], [])
  Piece{Text.choose(String,html,value,"Html.Text{" ++ value ++ "}"), List.append(&2,Json.Json,calls,more)}

def attribute(entry: Piece, name: String, tail: Fields) -> Fields:
  Piece{code,calls} = entry
  Fields{attrs,more} = tail
  Fields{Text.Field{name,code} <> attrs, List.append(&2,Json.Json,calls,more)}

def tag_code(+name: String, +empty: Bool, fields: Fields, link: Forms.Link, children: Piece) -> Piece:
  Fields{attrs,calls} = fields
  Forms.Link{key,expr,_} = link
  Piece{+body,more} = children
  +fields = "[" ++ String.join(field_code(attrs,key,expr),", ") ++ "]"
  +args = String.quote(name) ++ ", " ++ fields
  code = Text.choose(String, String.is_empty(name),"Html.Fragment{[" ++ body ++ "]}",
    Text.choose(String, empty,"Html.Void{" ++ args ++ "}","Html.Element{" ++ args ++ ", [" ++ body ++ "]}"))
  Piece{code, List.append(&2,Json.Json,calls,more)}

def routes(view: View) -> Json.Json:
  match view:
    case View{_,_,_,r,_,_}: r

def checked(name: String, fields: Fields, form: Json.Json, view: View, pos: Nat) -> ResultOf(Forms.Link):
  Fields{attrs,_} = fields
  validated(Forms.validate(String.to_lower(name),attrs,form,routes(view)),pos)

def nested_form(+name: String, parent: Json.Json, link: Forms.Link) -> Json.Json:
  Forms.Link{_,_,route} = link
  Text.choose(Json.Json, String.eq(String.to_lower(name),"form"), route,parent)

def direct_url(+text: String) -> Bool:
  +trimmed = String.trim(text)
  +after_name = Lex.rest(Lex.token(Lex.Cursor{String.drop(trimmed, 3n), 3n}, Lex.Horizontal{}))
  Lex.select(Bool, String.starts_with(trimmed, "url") && Lex.begins(after_name, "("),
    _ => Scope.closing(Lex.balanced("(", ")", 1n, Lex.advance(after_name, 1n))),
    _ => False{})

def single_raw_url(nodes: List<&2, P.Node>, view: View) -> Bool:
  match nodes:
    case P.Raw{start, end} <> Nil{}: direct_url(section(view, start, end))
    case _: False{}

def typed_attr(+tag: String, +key: String, nodes: List<&2, P.Node>, view: View) -> Bool:
  +target = Forms.attribute(String.to_lower(tag))
  Lex.select(Bool, (Bool.not(String.is_empty(target)) && String.eq(String.to_lower(key), target)) || Bool.not(String.is_empty(Forms.hx_verb(String.to_lower(key)))),
    _ => single_raw_url(nodes, view),
    _ => False{})

@unsafe
def render(nodes: List<&2,P.Node>, +mode: Mode, +view: View, +form: Json.Json) -> ResultOf(Piece):
  match nodes:
    case Nil{}: plain("")
    case node <> remaining:
      do Result<&2,&2,Error,Piece>:
        first : Piece <- item(node,mode,view,form)
        rest : Piece <- render(remaining,mode,view,form)
        return join(first,rest,separator(mode))

def expression(nodes: List<&2,P.Node>, +view: View, form: Json.Json, end: Nat) -> ResultOf(Piece):
  do Result<&2,&2,Error,Piece>:
    inside : Piece <- render(nodes,Code{0n,String.length(source(view))},view,form)
    hole(inside,end)

def linked_piece(link: Forms.Link, calls: List<&2, Json.Json>) -> Piece:
  Forms.Link{_, expr, _} = link
  Piece{expr, calls}

def resolve_htmx(+tag: String, +key: String, +routes: Json.Json, +piece: Piece, end: Nat) -> ResultOf(Piece):
  Piece{code, calls} = piece
  do Result<&2, &2, Error, Piece>:
    link : Forms.Link <- validated(Forms.typed(Forms.url_argument(code), tag, [], routes, key), end)
    return linked_piece(link, calls)

def typed_value(tag: String, name: String, nodes: List<&2, P.Node>, +view: View, form: Json.Json, +end: Nat) -> ResultOf(Piece):
  +key = String.to_lower(name)
  +index = routes(view)
  do Result<&2, &2, Error, Piece>:
    +piece : Piece <- expression(nodes, no_urls(view), form, end)
    Lex.select(ResultOf(Piece), String.is_empty(Forms.hx_verb(key)) || Forms.no_routes(index),
      _ => Done{piece}, _ => resolve_htmx(tag, key, index, piece, end))

def attr_value(children: List<&2,P.Node>, +view: View, +form: Json.Json, +tag: String, +name: String) -> ResultOf(Piece):
  match children:
    case Nil{}: plain(String.quote(name))
    case P.Static{+start,end} <> _:
      View{text,_,_,_,entities,_} = view
      plain(String.quote(Entities.decode(String.take(String.drop(text,start),Nat.sub(end,start)),entities)))
    case P.Hole{_,+end,_,+nodes} <> _:
      Lex.select(ResultOf(Piece), typed_attr(tag, name, nodes, view),
        _ => typed_value(tag, name, nodes, view, form, end),
        _ => expression(nodes, view, form, end))
    case _: Fail{At{0n,"Invalid BSX attribute"}}

def attributes(nodes: List<&2,P.Node>, +view: View, +form: Json.Json, +tag: String) -> ResultOf(Fields):
  match nodes:
    case Nil{}: Done{Fields{[],[]}}
    case P.Attribute{+key,value} <> rest:
      do Result<&2,&2,Error,Fields>:
        field : Piece <- attr_value(value,view,form,tag,key)
        tail : Fields <- attributes(rest,view,form,tag)
        return attribute(field,key,tail)
    case _: Fail{At{0n,"Invalid BSX attribute list"}}

def element(+view: View, +form: Json.Json, +name: String, at: Nat, empty: Bool, attrs: List<&2,P.Node>, children: List<&2,P.Node>) -> ResultOf(Piece):
  do Result<&2,&2,Error,Piece>:
    +fields : Fields <- attributes(attrs,view,form,name)
    +link : Forms.Link <- checked(name,fields,form,view,at)
    body : Piece <- render(children,Children{},view,nested_form(name,form,link))
    return tag_code(name,empty,fields,link,body)

def item(node: P.Node, +mode: Mode, +view: View, +form: Json.Json) -> ResultOf(Piece):
  match node:
    case P.Raw{start,end}: raw(mode,view,start,end)
    case P.Static{start,end}: text_node(view,start,end)
    case P.Hole{pos,end,explicit,code}:
      do Result<&2,&2,Error,Piece>:
        value : Piece <- expression(code,view,form,end)
        return child_expression(value,view,pos,explicit,form)
    case P.Tag{name,+pos,opening,+end,empty,attrs,children}:
      Lex.select(ResultOf(Piece),wanted(mode,pos), _ =>
        do Result<&2,&2,Error,Piece>:
          value : Piece <- element(view,form,name,opening,empty,attrs,children)
          return wrap(mode,value,section(view,pos,end)), _ => plain(""))
    case _: Fail{At{0n,"Unexpected BSX attribute in markup"}}
