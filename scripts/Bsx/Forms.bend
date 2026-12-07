import Base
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

def destination_override(attrs: List<&2, Text.Field>) -> Bool:
  match attrs:
    case Nil{}: False{}
    case Text.Field{key, _} <> rest: Bool.not(String.is_empty(hx_verb(key))) || destination_override(rest)

def control(+tag: String, +attrs: List<&2, Text.Field>, +form: Json.Json) -> Checked(Unit):
  +allowed = Doc.get(form, "allowed")
  +named = present(attrs, "name")
  +value = field(attrs, "name", "")
  do Result<&2, &2, String, Unit>:
    _ : Unit <- require(Bool.not(String.eq(tag, "form")), "A typed form cannot contain another form")
    _ : Unit <- require(Bool.not(present(attrs, "formmethod") || present(attrs, "formaction") || present(attrs, "formenctype") || destination_override(attrs)),
      "A typed form cannot override its destination on a submit button")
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

def match_call(browser: Bool, captures: List<&2, String>, prefix: String, +name: String,
               +params: List<&2, Json.Json>, spec: String, +query: String) -> Checked(String):
  match browser:
    case True{}: Done{prefix ++ "path_" ++ name ++ "(" ++ String.join(captures, ", ") ++ ")"}
    case False{}:
      do Result<&2, &2, String, String>:
        _ : Unit <- require(Bool.not(String.ends_with(spec, "?") && String.is_empty(query)), "Empty query template")
        values : List<&2, Text.Field> <- pairs(Text.choose(List<&2, String>, String.is_empty(query), [], String.split(query, '&')), params, name, [])
        args : List<&2, String> <- arguments(params, values)
        return prefix ++ "url_" ++ name ++ "(" ++ String.join(List.append(&2, String, captures, args), ", ") ++ ")"

def call(browser: Bool, +route: Json.Json, +spec: String, +query: String) -> Checked(String):
  +params = Doc.items(Doc.get(route,"query"))
  +captures = Doc.strings(Doc.items(Doc.get(route,"captures")))
  +prefix = Doc.text(Doc.get(route,"alias")) ++ "."
  +name = label(route)
  match_call(browser, captures, prefix, name, params, spec, query)

def one(candidates: List<&2, Json.Json>, route: String) -> Checked(Json.Json):
  match candidates:
    case Nil{}: Fail{"Unknown OpenAPI route " ++ route}
    case op <> Nil{}: Done{op}
    case _: Fail{"Ambiguous OpenAPI route " ++ route}

type Link is Data:
  Link{attribute: String, expression: String, form: Json.Json}

def resolve(parts: String & String, +routes: Json.Json, +spec: String, +form: Bool, +get: Bool,
            verb: String, name: String, attrs: List<&2, Text.Field>) -> Checked(Link):
  (path, query) = parts
  +key = String.to_upper(verb) ++ " " ++ path
  do Result<&2, &2, String, Link>:
    +op : Json.Json <- one(Doc.items(Doc.get(routes,key)), key)
    _ : Unit <- require(Bool.not(form && Bool.not(get) && Doc.truth(Doc.get(op, "jsonBody"))),
      label(op) ++ " does not accept URL-encoded forms")
    _ : Unit <- require(Bool.not(form && Bool.not(get)) || String.eq(String.to_lower(string(Json.parse(
      field(attrs,"enctype","\"application/x-www-form-urlencoded\"")))), "application/x-www-form-urlencoded"),
      "A typed POST form requires application/x-www-form-urlencoded")
    expression : String <- call(form && get, op, spec, query)
    return Link{name, expression, op}

def link(+tag: String, +attrs: List<&2, Text.Field>, routes: Json.Json, +name: String, args: String) -> Checked(Link):
  +hx = hx_verb(name)
  +form = String.eq(tag,"form") && String.is_empty(hx)
  +verb = Text.choose(String, form, String.to_lower(string(Json.parse(field(attrs,"method","\"get\"")))), Text.choose(String, String.is_empty(hx), "get", hx))
  +get = String.eq(verb,"get")
  do Result<&2, &2, String, Link>:
    +spec : String <- template(args)
    _ : Unit <- require(Bool.not(form && destination_override(attrs)), "A typed form cannot override its destination with an HTMX request attribute")
    _ : Unit <- require(unique(attrs), "Duplicate attribute on a typed link or form")
    _ : Unit <- require(Bool.not(form) || get || String.eq(verb,"post"), "Use a literal GET or POST method on a typed form")
    _ : Unit <- require(Bool.not(form && get && String.contains(spec,"?")), "GET form query values belong in named form controls")
    parts : String & String = Text.split_first(spec,'?')
    resolve(parts, routes, spec, form, get, verb, name, attrs)

def attribute(tag: String) -> String:
  match tag:
    case "form": "action"
    case "a": "href"
    case _: ""

def typed(arg: Maybe<&2, String>, tag: String, attrs: List<&2, Text.Field>, routes: Json.Json, name: String) -> Checked(Link):
  match arg:
    case None{}: Done{Link{"","",Json.Null{}}}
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
