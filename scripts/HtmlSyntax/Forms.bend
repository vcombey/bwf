import Base
import ../Tooling/Names.bend as Names
import ../../libs/openapi/Url.bend as Url
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Document.bend as Doc

def Checked(-A: Data) -> Type:
  Result<&2, &2, String, A>

def require(ok: Bool, message: String) -> Checked(Unit):
  match ok:
    case True{}: Done{Unit{}}
    case False{}: Fail{message}

def label(route: Json.Json) -> String:
  Doc.text(Doc.get(route, "name"))

def string(result: Result<&2, &2, String, Json.Json>) -> String:
  match result:
    case Done{Json.Str{s}}: s
    case _: ""

def field(attrs: List<&2, Text.Field>, key: String, fallback: String) -> String:
  Text.value_or(Text.lookup(attrs, key), fallback)

def lower(attrs: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match attrs:
    case Nil{}: []
    case Text.Field{key, value} <> rest: Text.Field{String.to_lower(key), value} <> lower(rest)

def present(attrs: List<&2, Text.Field>, key: String) -> Bool:
  Maybe.is_some(&2, String, Text.lookup(attrs, key))

def unique(attrs: List<&2, Text.Field>) -> Bool:
  match attrs:
    case Nil{}: True{}
    case Text.Field{key, _} <> +rest: Bool.not(present(rest, key)) && unique(rest)

def hx_method(key: String) -> String:
  match key:
    case "hx-get": "get"
    case "hx-post": "post"
    case "hx-put": "put"
    case "hx-patch": "patch"
    case "hx-delete": "delete"
    case _: ""

def hx_verb(+name: String) -> String:
  hx_method(Text.choose(String, String.starts_with(name, "data-"), String.drop(name, 5n), name))

def literal_attr(attrs: List<&2,Text.Field>, key: String) -> String:
  string(Json.parse(field(attrs,key,"")))

def bound(+attrs: List<&2,Text.Field>, +html: String, rule: Json.Json) -> Bool:
  match rule:
    case Json.Number{n}: Bool.not(present(attrs,html)) || String.eq(literal_attr(attrs,html),n)
    case _: True{}

def enum_value(values: List<&2,Json.Json>, +wire: String) -> Bool:
  match values:
    case Nil{}: False{}
    case Json.Str{value} <> rest: String.eq(value,wire) || enum_value(rest,wire)
    case value <> rest: String.eq(Result.default(&2,&2,String,String,Json.render(value),""),wire) || enum_value(rest,wire)

def scalar_schema(+schema: Json.Json) -> Json.Json:
  Text.choose(Json.Json,String.eq(Doc.text(Doc.get(schema,"type")),"array"),Doc.get(schema,"items"),schema)

def possible_bounds(+attrs: List<&2,Text.Field>, low: String, high: String) -> Bool:
  +a = literal_attr(attrs,low)
  +b = literal_attr(attrs,high)
  Bool.not(Url.integer(a) && Url.integer(b)) || Url.integer_le(a,b)

def compatible_control(+tag: String, +attrs: List<&2,Text.Field>, +schema: Json.Json, +name: String) -> Checked(Unit):
  +kind = Doc.text(Doc.get(schema,"type"))
  +input = String.to_lower(literal_attr(attrs,"type"))
  +choice = String.eq(input,"checkbox") || String.eq(input,"radio")
  +options = Doc.get(scalar_schema(schema),"enum")
  +value = literal_attr(attrs,"value")
  do Result<&2,&2,String,Unit>:
    _ : Unit <- require(unique(attrs),"Duplicate attribute on form control " ++ name)
    _ : Unit <- require(Bool.not(String.eq(tag,"input") && String.eq(input,"file")),"File inputs require a multipart operation")
    _ : Unit <- require(Bool.not(String.eq(tag,"select") && present(attrs,"multiple") && Doc.exists(schema)) || String.eq(kind,"array"),name ++ ": multiple selections require an array")
    _ : Unit <- require(Bool.not(String.eq(input,"checkbox") && String.eq(kind,"boolean") && present(attrs,"value") && String.starts_with(field(attrs,"value",""),"\"")) || String.eq(value,"true") || String.eq(value,"false"),name ++ ": checkbox value must be true or false")
    _ : Unit <- require(Bool.not((choice || String.eq(tag,"option")) && Doc.exists(options) && String.starts_with(field(attrs,"value",""),"\"")) || enum_value(Doc.items(options),value),name ++ ": value is outside the enum")
    _ : Unit <- require(possible_bounds(attrs,"min","max") && possible_bounds(attrs,"minlength","maxlength"),name ++ ": inverted HTML bounds")
    require(bound(attrs,"maxlength",Doc.get(schema,"maxLength")) && bound(attrs,"minlength",Doc.get(schema,"minLength")) &&
      bound(attrs,"min",Doc.get(schema,"minimum")) && bound(attrs,"max",Doc.get(schema,"maximum")),name ++ ": HTML constraint disagrees with OpenAPI")

def destination_attr(field: Text.Field) -> Bool:
  Text.Field{key,_} = field
  List.contains(~String,~String.eq,["formmethod","formaction","formenctype","hx-get","hx-post","hx-put","hx-delete","hx-patch","data-hx-get","data-hx-post","data-hx-put","data-hx-delete","data-hx-patch"],key)

def changes_destination(attrs: List<&2,Text.Field>) -> Bool:
  List.any(~&2,~Text.Field,~destination_attr,attrs)

def preview_names(attrs: List<&2,Text.Field>) -> String:
  Doc.text(Doc.get(Result.default(&2,&2,String,Json.Json,Json.parse(literal_attr(attrs,"hx-headers")),Json.Null{}),"BWF-Validate"))

def known_selection(xs: List<&2,String>, +controls: Json.Json, +seen: List<&2,String>) -> Bool:
  match xs:
    case Nil{}: True{}
    case item <> rest:
      +key = String.trim(item)
      Doc.exists(Doc.get(controls,key)) && Bool.not(List.contains(~String,~String.eq,seen,key)) && known_selection(rest,controls,key <> seen)

def other_destination(value: Text.Field) -> Bool:
  Text.Field{+key,v} = value
  Bool.not(String.eq(key,"hx-post")) && destination_attr(Text.Field{key,v})

def preview(+attrs: List<&2,Text.Field>, +form: Json.Json) -> Checked(Unit):
  +scope = preview_names(attrs)
  +dest = Doc.text(Doc.get(form,"destination"))
  do Result<&2,&2,String,Unit>:
    _ : Unit <- require(Doc.truth(Doc.get(form,"live")) && Bool.not(String.is_empty(dest)) &&
      String.eq(field(attrs,"hx-post",""),dest) && Bool.not(List.any(~&2,~Text.Field,~other_destination,attrs)),
      "A typed form cannot override its destination")
    _ : Unit <- require(Bool.not(String.is_empty(scope)) && (String.eq(scope,"*") || known_selection(String.split(scope,','),Doc.get(form,"controls"),[])),
      "Invalid BWF-Validate selection for " ++ label(form))
    require(Bool.not(present(attrs,"hx-params")) || String.eq(literal_attr(attrs,"hx-params"),scope),"hx-params disagrees with BWF-Validate")

def control(+tag: String, +attrs: List<&2, Text.Field>, +form: Json.Json) -> Checked(Unit):
  +allowed = Doc.get(form, "allowed")
  +named = present(attrs, "name")
  +value = field(attrs, "name", "")
  do Result<&2, &2, String, Unit>:
    _ : Unit <- require(Bool.not(String.eq(tag, "form")), "A typed form cannot contain another form")
    _ : Unit <- Lex.select(Checked(Unit),changes_destination(attrs),_ => preview(attrs,form),_ => Done{Unit{}})
    +rule : Json.Json = Doc.get(Doc.get(form,"controls"),string(Json.parse(value)))
    _ : Unit <- require(Bool.not(Doc.truth(Doc.get(form,"live")) && named && String.eq(String.to_lower(literal_attr(attrs,"type")),"password")) ||
      Doc.truth(Doc.get(rule,"secret")),"Password controls require format: password or writeOnly: true")
    _ : Unit <- require(Bool.not(Doc.truth(Doc.get(form,"live")) && Doc.truth(Doc.get(rule,"secret")) && present(attrs,"value")),
      "A secret form control cannot have a value attribute")
    _ : Unit <- compatible_control(tag,attrs,Text.choose(Json.Json,String.eq(tag,"option"),Doc.get(form,"selection"),rule),string(Json.parse(value)))
    require(Bool.not(Doc.exists(allowed) && named && List.contains(~String, ~String.eq, ["input","select","textarea","button"], tag))
      || (String.starts_with(value, "\"") && Doc.contains(Doc.items(allowed), string(Json.parse(value)))),
      "Unknown form field " ++ value ++ " for " ++ label(form))

def url_argument(+expr: String) -> Maybe<&2, String>:
  +start = String.trim_start(String.drop(expr, 1n))
  +args = String.trim_start(String.drop(start, 3n))
  Lex.select(Maybe<&2, String>, String.starts_with(expr, "(") && String.starts_with(start, "url") && String.starts_with(args, "("),
    _ => Some{String.trim_start(String.drop(args, 1n))}, _ => None{})

def literal(result: Result<&2, &2, String, Json.Json>) -> Checked(String):
  match result:
    case Done{Json.Str{s}}: Done{s}
    case _: Fail{"url() needs one literal OpenAPI path template"}

def template(+args: String) -> Checked(String):
  +inner = String.trim_end(String.take(args, Nat.sub(String.length(args), 1n)))
  do Result<&2, &2, String, String>:
    _ : Unit <- require(String.ends_with(args, ")") && String.ends_with(inner, ")"), "url() needs one literal OpenAPI path template")
    literal(Json.parse(String.trim(String.take(inner, Nat.sub(String.length(inner), 1n)))))

def hole(+text: String) -> Maybe<&2, String>:
  +word = String.take(String.drop(text, 1n), Nat.sub(String.length(text), 2n))
  +cursor : Lex.Cursor = Lex.Cursor{word, 0n}
  +valid = String.starts_with(text,"{") && String.ends_with(text,"}") &&
    Lex.identifier_start(Maybe.default(&2, Char, String.get(word,0n), Chr{0})) &&
    String.is_empty(Lex.text(Lex.rest(Lex.token(cursor, Lex.Identifier{}))))
  Text.choose(Maybe<&2, String>, valid, Some{word}, None{})

def contains_query(params: List<&2, Json.Json>, +key: String) -> Bool:
  match params:
    case Nil{}: False{}
    case Json.Arr{Json.Str{name} <> _} <> tail: String.eq(name, key) || contains_query(tail, key)
    case _ <> rest: contains_query(rest, key)

@unsafe
def pairs(values: List<&2, String>, +params: List<&2, Json.Json>, +name: String, +known: List<&2, Text.Field>) -> Checked(List<&2, Text.Field>):
  match values:
    case Nil{}: Done{known}
    case +pair <> rest:
      query_pair(Text.split_first(pair, '='), pair, params, name, known, next => pairs(rest, params, name, next))

def query_pair(parts: String & String, +pair: String, +params: List<&2, Json.Json>, name: String,
               +known: List<&2, Text.Field>, resume: List<&2, Text.Field> -> Checked(List<&2, Text.Field>)) -> Checked(List<&2, Text.Field>):
  (+key, +value) = parts
  +equals = String.contains(pair, "=")
  +arg = hole(Text.choose(String, equals, value, key))
  +variable = Text.value_or(arg, "")
  +label = Text.choose(String, equals, key, variable)
  do Result<&2, &2, String, List<&2, Text.Field>>:
    _ : Unit <- require(Bool.not(String.is_empty(variable)), "Expected {name} or key={variable}, got '" ++ pair ++ "'")
    _ : Unit <- require(contains_query(params, label), "Unknown query parameter '" ++ label ++ "' for " ++ name)
    _ : Unit <- require(Bool.not(present(known, label)), "Duplicate query parameter '" ++ label ++ "'")
    resume(Text.Field{label, variable} <> known)

def arguments(params: List<&2, Json.Json>, +values: List<&2, Text.Field>) -> Checked(List<&2, String>):
  match params:
    case Nil{}: Done{[]}
    case Json.Arr{Json.Str{+key} <> Json.Boolean{required} <> Nil{}} <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        _ : Unit <- require(Bool.not(required) || present(values, key), "Missing required query parameter '" ++ key ++ "'")
        tail : List<&2, String> <- arguments(rest, values)
        return field(values, key, "None{}") <> tail
    case _: Fail{"Invalid query parameter descriptor"}

type UrlUse is Data:
  GetLink{}
  GetForm{}
  Request{}
  Redirect{}

def query_args(use: UrlUse, name: String, +params: List<&2, Json.Json>, spec: String, +query: String) -> Checked(List<&2, String>):
  match use:
    case GetForm{}: Done{[]}
    case _:
      do Result<&2, &2, String, List<&2, String>>:
        _ : Unit <- require(Bool.not(String.ends_with(spec, "?") && String.is_empty(query)), "Empty query template")
        values : List<&2, Text.Field> <- pairs(Text.choose(List<&2, String>, String.is_empty(query), [], String.split(query, '&')), params, name, [])
        arguments(params, values)

def expression(use: UrlUse, +prefix: String, +value: String, has_query: Bool) -> String:
  match use:
    case Redirect{}: prefix ++ "To" ++ value
    case GetLink{}: prefix ++ "location(" ++ prefix ++ "To" ++ value ++ ")"
    case Request{}: prefix ++ "request_url(" ++ prefix ++ "Submit" ++ value ++ ")"
    case GetForm{}: Text.choose(String, has_query,
      prefix ++ "request_url(" ++ prefix ++ "Submit" ++ value ++ ")",
      prefix ++ "location(" ++ prefix ++ "To" ++ value ++ ")")

def call(+use: UrlUse, +route: Json.Json, spec: String, query: String) -> Checked(String):
  +params = Doc.items(Doc.get(route,"query"))
  captures = Doc.strings(Doc.items(Doc.get(route,"captures")))
  prefix = Doc.text(Doc.get(route,"alias")) ++ "."
  +name = label(route)
  do Result<&2, &2, String, String>:
    args : List<&2, String> <- query_args(use, name, params, spec, query)
    value : String = Names.first_upper(name) ++ "{" ++ String.join(List.append(&2, String, captures, args), ", ") ++ "}"
    return expression(use, prefix, value, Bool.not(List.is_empty(&2, Json.Json, params)))

def one(candidates: List<&2, Json.Json>, route: String) -> Checked(Json.Json):
  match candidates:
    case Nil{}: Fail{"Unknown OpenAPI route " ++ route}
    case op <> Nil{}: Done{op}
    case _: Fail{"Ambiguous OpenAPI route " ++ route}

type Link is Data:
  Link{attribute: String, expression: String, form: Json.Json}

def count(fields: List<&2, Text.Field>, +key: String, +kind: String) -> Nat:
  match fields:
    case Nil{}: 0n
    case Text.Field{name,tag} <> rest:
      Nat.add(Text.choose(Nat,String.eq(key,name) && String.eq(kind,tag),1n,0n),count(rest,key,kind))

def cardinality_rules(rules: Doc.Fields, +fields: List<&2,Text.Field>, +opaque: Bool, +op: String) -> Checked(Unit):
  match rules:
    case Nil{}: Done{Unit{}}
    case (+name,+schema) <> rest:
      +plain = count(fields,name,"field")
      +radio = count(fields,name,"radio")
      +button = count(fields,name,"submit")
      +total = Nat.add(plain,Nat.add(Text.choose(Nat,Nat.is_gt(radio,0n),1n,0n),Text.choose(Nat,Nat.is_gt(button,0n),1n,0n)))
      do Result<&2,&2,String,Unit>:
        _ : Unit <- require(opaque || Bool.not(Doc.truth(Doc.get(schema,"present"))) || Nat.is_gt(total,0n),"Missing required form field " ++ name ++ " for " ++ op)
        _ : Unit <- require(String.eq(Doc.text(Doc.get(schema,"type")),"array") || Nat.is_le(total,1n),"Duplicate scalar form field " ++ name ++ " for " ++ op)
        cardinality_rules(rest,fields,opaque,op)

def cardinality(rules: Json.Json, +form: Json.Json, +fields: List<&2,Text.Field>, external: Bool) -> Checked(Link):
  match rules:
    case Json.Obj{props}:
      do Result<&2,&2,String,Link>:
        _ : Unit <- cardinality_rules(props,fields,external || present(fields,""),label(form))
        return Link{"","",form}
    case _: Done{Link{"","",form}}

def resolve(parts: String & String, +routes: Json.Json, +spec: String, +form: Bool, use: UrlUse,
            +verb: String, name: String, attrs: List<&2, Text.Field>) -> Checked(Link):
  (path, query) = parts
  +get = String.eq(String.to_upper(verb), "GET")
  +key = String.to_upper(verb) ++ " " ++ path
  do Result<&2, &2, String, Link>:
    +op : Json.Json <- one(Doc.items(Doc.get(routes,key)), key)
    _ : Unit <- require(Bool.not(form && Bool.not(get) && Doc.truth(Doc.get(op, "jsonBody"))),
      label(op) ++ " does not accept URL-encoded forms")
    _ : Unit <- require(Bool.not(form && Bool.not(get)) || String.eq(String.to_lower(string(Json.parse(
      field(attrs,"enctype","\"application/x-www-form-urlencoded\"")))), "application/x-www-form-urlencoded"),
      "A typed POST form requires application/x-www-form-urlencoded")
    expression : String <- call(use, op, spec, query)
    return Link{name, expression, op}

def link(+tag: String, +attrs: List<&2, Text.Field>, routes: Json.Json, +name: String, args: String) -> Checked(Link):
  +hx = hx_verb(name)
  +form = String.eq(tag,"form") && String.is_empty(hx)
  +verb = Text.choose(String, form, String.to_lower(string(Json.parse(field(attrs,"method","\"get\"")))), Text.choose(String, String.is_empty(hx), "get", hx))
  +get = String.eq(verb,"get")
  do Result<&2, &2, String, Link>:
    +spec : String <- template(args)
    _ : Unit <- require(Bool.not(form && changes_destination(attrs)), "A typed form cannot override its destination")
    _ : Unit <- require(unique(attrs), "Duplicate attribute on a typed link or form")
    _ : Unit <- require(Bool.not(form) || get || String.eq(verb,"post"), "Use a literal GET or POST method on a typed form")
    _ : Unit <- require(Bool.not(form && get && String.contains(spec,"?")), "GET form query values belong in named form controls")
    parts : String & String = Text.split_first(spec,'?')
    use : UrlUse = Text.choose(UrlUse, get, Text.choose(UrlUse, form, GetForm{}, GetLink{}), Request{})
    resolve(parts, routes, spec, form, use, verb, name, attrs)

def attribute(tag: String) -> String:
  match tag:
    case "form": "action"
    case "a": "href"
    case _: ""

def route_fields(value: Json.Json) -> Doc.Fields:
  match value:
    case Json.Obj{fields}: fields
    case _: []

def left(pair: String & String) -> String:
  (a,_) = pair
  a

def right(pair: String & String) -> String:
  (_,b) = pair
  b

def target(rows: Doc.Fields, +literal: String) -> Maybe<&2,String>:
  match rows:
    case Nil{}: None{}
    case (key,_) <> rest:
      +path = right(Text.split_first(key,' '))
      Lex.select(Maybe<&2,String>,String.eq(path,literal),_ => Some{path},_ => target(rest,literal))

def connected(path: Maybe<&2,String>, +attrs: List<&2,Text.Field>, +routes: Json.Json, +value: String) -> Checked(Link):
  match path:
    case None{}: Done{Link{"","",Json.Null{}}}
    case Some{spec}:
      +method = String.to_upper(literal_attr(attrs,"method"))
      +verb = Text.choose(String,present(attrs,"method"),method,"GET")
      +key = verb ++ " " ++ spec
      do Result<&2,&2,String,Link>:
        _ : Unit <- require(unique(attrs),"Duplicate attribute on a typed link or form")
        _ : Unit <- require(Bool.not(changes_destination(attrs)),"A typed form cannot override its destination")
        +op : Json.Json <- one(Doc.items(Doc.get(routes,key)),key)
        _ : Unit <- require(Bool.not(String.eq(verb,"POST") && Doc.truth(Doc.get(op,"jsonBody"))),label(op) ++ " does not accept URL-encoded forms")
        _ : Unit <- require(Bool.not(String.eq(verb,"POST") && present(attrs,"enctype")) || String.eq(String.to_lower(literal_attr(attrs,"enctype")),"application/x-www-form-urlencoded"),"A typed POST form requires application/x-www-form-urlencoded")
        return Link{"action",value,op}

def implicit(+attrs: List<&2,Text.Field>, +routes: Json.Json) -> Checked(Link):
  +value = field(attrs,"action","")
  path = left(Text.split_first(literal_attr(attrs,"action"),'?'))
  connected(target(route_fields(routes),path),attrs,routes,value)

def typed(arg: Maybe<&2, String>, +tag: String, attrs: List<&2, Text.Field>, routes: Json.Json, name: String) -> Checked(Link):
  match arg:
    case None{}: Lex.select(Checked(Link),String.eq(tag,"form"),_ => implicit(attrs,routes),_ => Done{Link{"","",Json.Null{}}})
    case Some{args}: link(tag, attrs, routes, name, args)

def no_routes(routes: Json.Json) -> Bool:
  match routes:
    case Json.Null{}: True{}
    case _: False{}

def validate(+tag: String, fields: List<&2, Text.Field>, +form: Json.Json, +routes: Json.Json) -> Checked(Link):
  +attrs = lower(fields)
  +name = attribute(tag)
  do Result<&2, &2, String, Link>:
    _ : Unit <- Lex.select(Checked(Unit), Doc.exists(form), _ => control(tag, attrs, form), _ => Done{Unit{}})
    typed(Text.choose(Maybe<&2, String>, no_routes(routes), None{}, url_argument(field(attrs, name, ""))), tag, attrs, routes, name)
