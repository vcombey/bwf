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
  View{source: String, funcs: List<&2, Json.Json>, scopes: List<&2, Json.Json>, routes: Json.Json, entities: Json.Json, owners: Doc.Fields, rewrite_urls: Bool}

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
    case View{text, _, _, _, _, _, _}: text

def section(+view: View, +begin: Nat, end: Nat) -> String:
  String.take(String.drop(source(view),begin), Nat.sub(end,begin))

def plain(code: String) -> ResultOf(Piece):
  Done{Piece{code,[]}}

def no_urls(view: View) -> View:
  match view:
    case View{text, funcs, scopes, routes, entities, owners, _}: View{text, funcs, scopes, routes, entities, owners, False{}}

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
      View{_,_,_,+routes,_,_,+active} = view
      +from = Nat.max(start,begin)
      +to = Nat.min(end,limit)
      +text = section(view, from, to)
      Lex.select(ResultOf(Piece), active && Nat.is_lt(from, to),
        _ => rewritten(Urls.rewrite(text, from, routes)),
        _ => plain(text))

def text_node(+view: View, start: Nat, end: Nat) -> ResultOf(Piece):
  View{_,_,_,_,entities,_,_} = view
  +value = section(view,start,end)
  Lex.select(ResultOf(Piece), String.is_empty(String.trim(value)) && String.contains(value,"\n"),
    _ => plain(""), _ => plain("Html.BwfTextNode{" ++ String.quote(Entities.decode(value,entities)) ++ "}"))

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
  View{source,+funcs,scopes,_,_,_,_} = view
  +vars = Scope.variables(scopes,position,source,funcs)
  +html = explicit || Scope.expression(value,vars,funcs)
  +func = Scope.component(value,vars,funcs)
  more = Text.choose(List<&2,Json.Json>, html && Doc.exists(form) && Doc.contains(funcs,func),
    [Json.Arr{[Json.Str{func}, form]}], [])
  Piece{Text.choose(String,html,value,"Html.BwfTextNode{" ++ value ++ "}"), List.append(&2,Json.Json,calls,more)}

def attribute(entry: Piece, name: String, tail: Fields) -> Fields:
  Piece{code,calls} = entry
  Fields{attrs,more} = tail
  Fields{Text.Field{name,code} <> attrs, List.append(&2,Json.Json,calls,more)}

def number(value: Json.Json) -> String:
  match value:
    case Json.Number{n}: n
    case _: ""

def rule_code(fields: Doc.Fields) -> List<&2,String>:
  match fields:
    case Nil{}: []
    case (name,+shape) <> rest:
      +schema = Forms.scalar_schema(shape)
      ("Html.ControlRule{" ++ String.quote(name) ++ "," ++ Text.choose(String,Doc.truth(Doc.get(shape,"present")) && String.eq(Doc.text(Doc.get(shape,"type")),"string"),"True{}","False{}") ++ "," ++ Text.choose(String,String.eq(Doc.text(Doc.get(schema,"type")),"boolean"),"True{}","False{}") ++ "," ++
        String.join([String.quote(number(Doc.get(schema,"minLength"))),String.quote(number(Doc.get(schema,"maxLength"))),
          String.quote(number(Doc.get(schema,"minimum"))),String.quote(number(Doc.get(schema,"maximum")))],",") ++ "}") <> rule_code(rest)

def missing_attr(attrs: List<&2,Text.Field>, add: Bool, +name: String, value: String) -> List<&2,String>:
  Text.choose(List<&2,String>,add && Bool.not(Forms.present(Forms.lower(attrs),name)),
    ["Text.Field{" ++ String.quote(name) ++ "," ++ String.quote(value) ++ "}"],[])

def tag_code(+name: String, +empty: Bool, fields: Fields, link: Forms.Link, children: Piece, +owner: Json.Json) -> Piece:
  Fields{+attrs,calls} = fields
  Forms.Link{key,expr,+route} = link
  Piece{+body,more} = children
  +rules = Doc.get(route,"controls")
  +form_rules = Text.choose(List<&2,String>, String.eq(String.to_lower(name),"form") && Doc.exists(rules),
    ["Text.Field{\"data-bwf-fields\", " ++ String.quote(Result.default(&2,&2,String,String,Json.render(rules),"{}")) ++ "}"], [])
  +closed = Text.choose(List<&2,String>, String.eq(String.to_lower(name),"form") && Doc.exists(Doc.get(route,"allowed")),["Text.Field{\"data-bwf-closed\", \"\"}"],[])
  +scope = Forms.preview_names(Forms.lower(attrs))
  params = Text.choose(List<&2,String>,Doc.truth(Doc.get(owner,"live")) && Forms.present(Forms.lower(attrs),"hx-post") &&
    Bool.not(Forms.present(Forms.lower(attrs),"hx-params") || String.is_empty(scope)),["Text.Field{\"hx-params\", " ++ String.quote(scope) ++ "}"],[])
  +live = Doc.truth(Doc.get(owner,"live"))
  +ui = missing_attr(attrs,live && String.eq(name,"ui-field"),"data-bwf-field","true")
  +fields = "[" ++ String.join(List.concat(&2,String,[field_code(attrs,key,expr),form_rules,closed,params,ui]),", ") ++ "]"
  +owner_rules = Doc.get(owner,"controls")
  +external = Forms.present(Forms.lower(attrs),"form") && Doc.exists(owner_rules)
  +adjusted = Text.choose(String,external,"Html.form_attrs([" ++ String.join(rule_code(Forms.route_fields(owner_rules)),",") ++ "]," ++
    Forms.field(Forms.lower(attrs),"form","\"\"") ++ "," ++ String.quote(String.to_lower(name)) ++ "," ++ fields ++ ")",fields)
  +args = String.quote(name) ++ ", " ++ adjusted
  +children = Text.choose(String,String.eq(String.to_lower(name),"form") && Doc.exists(rules),
    "Html.form_controls([" ++ body ++ "],[" ++ String.join(rule_code(Forms.route_fields(rules)),",") ++ "]," ++ Forms.field(Forms.lower(attrs),"id","\"\"") ++ ")", "[" ++ body ++ "]")
  code = Text.choose(String, String.is_empty(name),"Html.Fragment{[" ++ body ++ "]}",
    Text.choose(String, empty,"Html.Void{" ++ args ++ "}","Html.Element{" ++ args ++ ", " ++ children ++ "}"))
  Piece{code, List.append(&2,Json.Json,calls,more)}

def routes(view: View) -> Json.Json:
  match view:
    case View{_,_,_,r,_,_,_}: r

def checked(name: String, fields: Fields, form: Json.Json, view: View, pos: Nat) -> ResultOf(Forms.Link):
  Fields{attrs,_} = fields
  validated(Forms.validate(String.to_lower(name),attrs,form,routes(view)),pos)

def nested_form(+name: String, +parent: Json.Json, fields: Fields, link: Forms.Link) -> Json.Json:
  Fields{attrs,_} = fields
  Forms.Link{_,destination,+route} = link
  bound = Text.choose(Json.Json,Doc.truth(Doc.get(route,"live")),Json.Obj{Doc.put(Forms.route_fields(route),"destination",Json.Str{destination})},route)
  +selected = Doc.get(Doc.get(parent,"controls"),Forms.literal_attr(Forms.lower(attrs),"name"))
  Text.choose(Json.Json, String.eq(String.to_lower(name),"form"), bound,Text.choose(Json.Json,String.eq(String.to_lower(name),"select") && Doc.exists(parent),
    Json.Obj{Doc.put(Forms.route_fields(parent),"selection",selected)},parent))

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
      View{text,_,_,_,entities,_,_} = view
      plain(String.quote(Entities.decode(String.take(String.drop(text,start),Nat.sub(end,start)),entities)))
    case P.Hole{_,+end,_,+nodes} <> _:
      Lex.select(ResultOf(Piece), typed_attr(tag, name, nodes, view),
        _ => typed_value(tag, name, nodes, view, form, end),
        _ => expression(nodes, view, form, end))
    case _: Fail{At{0n,"Invalid HTML attribute"}}

def attributes(nodes: List<&2,P.Node>, +view: View, +form: Json.Json, +tag: String) -> ResultOf(Fields):
  match nodes:
    case Nil{}: Done{Fields{[],[]}}
    case P.Attribute{+key,value} <> rest:
      do Result<&2,&2,Error,Fields>:
        field : Piece <- attr_value(value,view,form,tag,key)
        tail : Fields <- attributes(rest,view,form,tag)
        return attribute(field,key,tail)
    case _: Fail{At{0n,"Invalid HTML attribute list"}}

def first_legend(nodes: List<&2,P.Node>) -> List<&2,P.Node>:
  match nodes:
    case Nil{}: []
    case P.Tag{+name,_,_,_,_,_,kids} <> rest:
      Lex.select(List<&2,P.Node>,String.eq(String.to_lower(name),"legend"),_ => kids,_ => first_legend(rest))
    case _ <> rest: first_legend(rest)

# Empty keys mark subtrees whose successful controls are known only after rendering.
def raw_fields(f: Fields) -> List<&2,Text.Field>:
  Fields{raw,_} = f
  Forms.lower(raw)

@unsafe
def candidates(nodes: List<&2,P.Node>, +view: View) -> ResultOf(List<&2,Text.Field>):
  match nodes:
    case Nil{}: Done{[]}
    case P.Hole{_,_,_,_} <> rest:
      do Result<&2,&2,Error,List<&2,Text.Field>>:
        tail : List<&2,Text.Field> <- candidates(rest,view)
        return Text.Field{"","dynamic"} <> tail
    case P.Tag{+tag,_,_,_,_,attrs,+children} <> rest:
      do Result<&2,&2,Error,List<&2,Text.Field>>:
        raw : Fields <- attributes(attrs,view,Json.Null{},tag)
        +fields : List<&2,Text.Field> = raw_fields(raw)
        +kind : String = String.to_lower(tag)
        +name : String = Forms.literal_attr(fields,"name")
        +input : String = String.to_lower(Forms.literal_attr(fields,"type"))
        +button : Bool = String.eq(kind,"button") || String.eq(input,"submit") || String.eq(input,"image")
        +off : Bool = Forms.present(fields,"disabled") || Forms.present(fields,"form")
        +control : Bool = List.contains(~String,~String.eq,["input","select","textarea","button"],kind)
        +unknown : Bool = (String.contains(kind,"-") && Forms.present(fields,"name")) || (Forms.present(fields,"name") && String.is_empty(name))
        +wire : Bool = control && Bool.not(off) && Bool.not(String.is_empty(name)) && Bool.not(String.eq(input,"reset") || String.eq(input,"button") || String.eq(input,"image") || (String.eq(kind,"button") && (String.eq(input,"reset") || String.eq(input,"button"))))
        +group : String = Text.choose(String,button,"submit",Text.choose(String,String.eq(input,"radio"),"radio", "field"))
        here : List<&2,Text.Field> = Text.choose(List<&2,Text.Field>,wire,[Text.Field{name,group}],Text.choose(List<&2,Text.Field>,unknown,[Text.Field{"","dynamic"}],[]))
        inside : List<&2,Text.Field> <- Lex.select(ResultOf(List<&2,Text.Field>),String.eq(kind,"fieldset") && off,
          _ => candidates(first_legend(children),view),_ => candidates(children,view))
        tail : List<&2,Text.Field> <- candidates(rest,view)
        return List.append(&2,Text.Field,here,List.append(&2,Text.Field,inside,tail))
    case _ <> rest: candidates(rest,view)

def verify_children(route: Forms.Link, +view: View, +nodes: List<&2,P.Node>, fields: Fields, at: Nat) -> ResultOf(Unit):
  Forms.Link{_,_,+form} = route
  Fields{attrs,_} = fields
  Lex.select(ResultOf(Unit),Doc.exists(form),_ =>
    do Result<&2,&2,Error,Unit>:
      names : List<&2,Text.Field> <- candidates(nodes,view)
      checked : Forms.Link <- validated(Forms.cardinality(Doc.get(form,"controls"),form,names,Forms.present(Forms.lower(attrs),"id")),at)
      return Unit{}, _ => Done{Unit{}})

def with_owners(view: View, owners: Doc.Fields) -> View:
  View{text,funcs,scopes,routes,entities,_,rewrite_urls} = view
  View{text,funcs,scopes,routes,entities,owners,rewrite_urls}

def owner_id(attrs: List<&2,P.Node>, +key: String) -> Bool:
  match attrs:
    case Nil{}: False{}
    case P.Attribute{name,_} <> rest: String.eq(String.to_lower(name),key) || owner_id(rest,key)
    case _ <> rest: owner_id(rest,key)

def owner_entry(+id: String, link: Forms.Link) -> Doc.Fields:
  Forms.Link{_,_,rule} = link
  Text.choose(Doc.Fields,String.is_empty(id),[],[(id,rule)])

@unsafe
def owners(nodes: List<&2,P.Node>, +view: View) -> ResultOf(Doc.Fields):
  match nodes:
    case Nil{}: Done{[]}
    case P.Tag{+name,_,+pos,_,_,+attrs,kids} <> rest:
      do Result<&2,&2,Error,Doc.Fields>:
        here : Doc.Fields <- Lex.select(ResultOf(Doc.Fields),String.eq(String.to_lower(name),"form") && owner_id(attrs,"id"),_ =>
          do Result<&2,&2,Error,Doc.Fields>:
            +fields : Fields <- attributes(attrs,view,Json.Null{},name)
            route : Forms.Link <- checked(name,fields,Json.Null{},view,pos)
            return owner_entry(Forms.literal_attr(raw_fields(fields),"id"),route),_ => Done{[]})
        inside : Doc.Fields <- owners(kids,view)
        tail : Doc.Fields <- owners(rest,view)
        return List.append(&2,Sigma<&2,&2,String,_ => Json.Json>,here,List.append(&2,Sigma<&2,&2,String,_ => Json.Json>,inside,tail))
    case _ <> rest: owners(rest,view)

def owner_view(mode: Mode, +tag: P.Node, +view: View) -> ResultOf(View):
  match mode:
    case Children{}: Done{view}
    case Code{_,_}:
      do Result<&2,&2,Error,View>:
        owned : Doc.Fields <- owners([tag],view)
        return with_owners(view,owned)

def owner(view: View, +attrs: List<&2,Text.Field>, parent: Json.Json) -> Json.Json:
  View{_,_,_,_,_,lookup,_} = view
  Text.choose(Json.Json,Forms.present(attrs,"form"),Doc.get(Json.Obj{lookup},Forms.literal_attr(attrs,"form")),parent)

def element(+view: View, +form: Json.Json, +name: String, +at: Nat, empty: Bool, attrs: List<&2,P.Node>, +children: List<&2,P.Node>) -> ResultOf(Piece):
  do Result<&2,&2,Error,Piece>:
    +fields : Fields <- attributes(attrs,view,form,name)
    +active : Json.Json = owner(view,raw_fields(fields),form)
    +link : Forms.Link <- checked(name,fields,active,view,at)
    body : Piece <- render(children,Children{},view,nested_form(name,form,fields,link))
    _ : Unit <- Lex.select(ResultOf(Unit),String.eq(String.to_lower(name),"form"),_ => verify_children(link,view,children,fields,at),_ => Done{Unit{}})
    return tag_code(name,empty,fields,link,body,active)

def item(node: P.Node, +mode: Mode, +view: View, +form: Json.Json) -> ResultOf(Piece):
  match node:
    case P.Raw{start,end}: raw(mode,view,start,end)
    case P.Static{start,end}: text_node(view,start,end)
    case P.Hole{pos,end,explicit,code}:
      do Result<&2,&2,Error,Piece>:
        value : Piece <- expression(code,view,form,end)
        return child_expression(value,view,pos,explicit,form)
    case P.Tag{+name,+pos,+opening,+end,+empty,+attrs,+children}:
      Lex.select(ResultOf(Piece),wanted(mode,pos), _ =>
        do Result<&2,&2,Error,Piece>:
          local : View <- owner_view(mode,P.Tag{name,pos,opening,end,empty,attrs,children},view)
          value : Piece <- element(local,form,name,opening,empty,attrs,children)
          return wrap(mode,value,section(view,pos,end)), _ => plain(""))
    case _: Fail{At{0n,"Unexpected HTML attribute in markup"}}
