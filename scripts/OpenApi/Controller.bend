import Base
import ../OpenApiCode/Parameters.bend as Params
import ../OpenApiCode/Routes.bend as Routes
import ../HtmlSyntax/Parser.bend as BSX
import ../HtmlSyntax/Urls.bend as Urls
import ../SqlSyntax/Declarations.bend as D
import ../Dialect/Source.bend as Source
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/SourceText.bend as SourceText
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def lookup(items: List<&2,D.Function>, +key: String) -> Maybe<&2,D.Function>:
  match items:
    case Nil{}: None{}
    case +item <> rest:
      D.Function{_,_,name,_,_} = item
      Lex.select(Maybe<&2,D.Function>,String.eq(name,key),_ => Some{item},_ => lookup(rest,key))

def returns_result(source: String, +end: Nat, op: String) -> Bool:
  +arrow = D.skip(Lex.Cursor{String.drop(source,end),end})
  +io = D.skip(Lex.advance(arrow,2n))
  +open = D.skip(D.word(io))
  +result = D.skip(Lex.advance(open,1n))
  +name = String.take(Lex.text(result),Nat.sub(Lex.at(D.word(result)),Lex.at(result)))
  +expected = op ++ "Result"
  String.eq(name,expected) || String.ends_with(name,"." ++ expected)

# Read route signatures only. Module imports in application files are untouched.
type Page is Data:
  Page{route: String, symbol: String, alias: String, source: String, functions: List<&2,D.Function>}

type Link is Data:
  Link{imports: String, code: String, defaults: String}

def import_text(link: Link) -> String:
  Link{header,_,_} = link
  header

def expression(link: Link) -> String:
  Link{_,code,_} = link
  code

def declarations(source: String) -> List<&2,D.Function>:
  D.functions(Lex.Cursor{D.mask(Lex.Cursor{source,0n}),0n},[])

def localized(params: List<&2,Text.Field>) -> Bool:
  match params:
    case Text.Field{_,first} <> _: String.ends_with(first,".Locale")
    case _: False{}

def defaults(link: Link) -> String:
  Link{_,_,code} = link
  code

def pattern(path: String) -> String:
  "/" ++ String.join(Routes.captures_for(Routes.path_segments(path)), "/")

# A GET declares the operations it accepts with typed form parameters.
def view_name(parts: String & String) -> String:
  (kind,_) = parts
  +name = Text.value_or(List.head(&2,String,List.reverse(&2,String,String.split(String.trim(kind),'.'))),"")
  Text.choose(String,String.ends_with(name,"View"),String.take(name,Nat.sub(String.length(name),4n)),"")

def form_name(+kind: String) -> String:
  Text.choose(String,String.contains(kind,"<"),view_name(Text.split_first(kind,'<')),"")

def parameters(fn: Maybe<&2,D.Function>) -> List<&2,Text.Field>:
  match fn:
    case Some{D.Function{_,_,_,_,params}}: params
    case _: []

def takes(params: List<&2,Text.Field>, +op: String) -> Bool:
  match params:
    case Nil{}: False{}
    case Text.Field{_,kind} <> rest: String.eq(form_name(kind),op) || takes(rest,op)

def ordinary(field: Text.Field) -> Bool:
  Text.Field{_,kind} = field
  String.is_empty(form_name(kind))

def arguments(params: List<&2,Text.Field>, +active: String, +index: Nat) -> List<&2,String>:
  match params:
    case Nil{}: []
    case Text.Field{_,kind} <> +rest:
      +op = form_name(kind)
      Lex.select(List<&2,String>,String.is_empty(op),_ =>
        ("a" ++ Nat.show(index)) <> arguments(rest,active,Nat.add(index,1n)),_ =>
        Text.choose(String,String.eq(op,active),"form","initial_" ++ op ++ "()") <> arguments(rest,active,index))

def get_action(fn: Maybe<&2,D.Function>, +alias: String, active: String) -> String:
  +params = parameters(fn)
  +lang = localized(params)
  +args = List.drop(&2,Text.Field,params,Text.choose(Nat,lang,1n,0n))
  +count = List.length(&2,Text.Field,List.filter(~Text.Field,~ordinary,args))
  Lex.select(String,Nat.is_eq(count,List.length(&2,Text.Field,args)),_ =>
    alias ++ ".action" ++ Text.choose(String,lang,"(locale)",""),_ =>
    String.join(Params.arguments(count,0)," => ") ++ " => " ++ alias ++ ".action(" ++
    Text.choose(String,lang,"locale,","") ++ String.join(arguments(args,active,0n),",") ++ ")")

def injected(pages: List<&2,Page>, +op: String) -> List<&2,Page>:
  match pages:
    case Nil{}: []
    case +item <> rest:
      Page{_,_,_,_,functions} = item
      +tail = injected(rest,op)
      Text.choose(List<&2,Page>,takes(parameters(lookup(functions,"action")),op),item <> tail,tail)

def repeated_form(params: List<&2,Text.Field>, +op: String) -> Bool:
  match params:
    case Nil{}: False{}
    case Text.Field{_,kind} <> +rest:
      Lex.select(Bool,String.eq(form_name(kind),op),_ => takes(rest,op),_ => repeated_form(rest,op))

def duplicate_get(pages: List<&2,Page>, +op: String) -> String:
  match pages:
    case Nil{}: ""
    case Page{route,_,_,_,functions} <> rest:
      Lex.select(String,repeated_form(parameters(lookup(functions,"action")),op),_ => route,_ => duplicate_get(rest,op))

def target_patterns(pages: List<&2,Page>) -> List<&2,String>:
  match pages:
    case Nil{}: []
    case Page{route,_,_,_,_} <> rest: String.quote(pattern(route)) <> target_patterns(rest)

def get_endpoints(pages: List<&2,Page>, +op: String) -> List<&2,String>:
  match pages:
    case Nil{}: []
    case Page{+route,+symbol,+alias,_,functions} <> rest:
      +kind = Text.choose(String,String.contains(route,"{"),"Api." ++ Routes.record_type(symbol,"Path"),"Unit")
      +action = get_action(lookup(functions,"action"),alias,op)
      ("Router.bind_runtime(~" ++ kind ++ ",Api.route_" ++ symbol ++ "(),Api.page_run_" ++ symbol ++
        "(form_layout(wire," ++ String.quote(pattern(route)) ++ ")," ++ action ++ "))") <> get_endpoints(rest,op)

def action(pages: List<&2,Page>, +alias: String) -> String:
  match pages:
    case Nil{}: alias ++ ".action"
    case Page{_,_,name,_,functions} <> rest:
      Lex.select(String,String.eq(alias,name),_ => get_action(lookup(functions,"action"),alias,""),_ => action(rest,alias))

def last_type(params: List<&2,Text.Field>) -> String:
  match params:
    case Text.Field{_,t} <> Nil{}: t
    case _ <> rest: last_type(rest)
    case Nil{}: ""

def section(+source: String, +start: Nat, end: Nat) -> String:
  String.take(String.drop(source,start),Nat.sub(end,start))

def body(item: Maybe<&2,D.Function>, +source: String) -> String:
  match item:
    case None{}: ""
    case Some{D.Function{_,+end,_,_,_}}:
      cursor : Lex.Cursor = Lex.Cursor{String.drop(source,end),end}
      section(source,end,Lex.at(D.body_end(D.next_line(cursor))))

def literal(value: Urls.Match) -> String:
  match value:
    case Urls.Literal{+quoted,_}: String.take(String.drop(quoted,1n),Nat.sub(String.length(quoted),2n))
    case _: ""

def attr_value(values: List<&2,BSX.Node>, source: String) -> String:
  match values:
    case BSX.Static{start,end} <> Nil{}: section(source,start,end)
    case BSX.Hole{_,_,_,BSX.Raw{start,end} <> Nil{}} <> Nil{}:
      +code = String.trim(section(source,start,end))
      Text.choose(String,String.starts_with(code,"url"),literal(Urls.match_literal(Lex.Cursor{String.drop(code,3n),0n})),"")
    case _: ""

def attr(fields: List<&2,BSX.Node>, +source: String, +key: String) -> String:
  match fields:
    case Nil{}: ""
    case BSX.Attribute{name,values} <> rest:
      Lex.select(String,String.eq(String.to_lower(name),key),_ =>
        attr_value(values,source),
        _ => attr(rest,source,key))
    case _ <> rest: attr(rest,source,key)

def owns(nodes: List<&2,BSX.Node>, +source: String, +route: String) -> Bool:
  match nodes:
    case Nil{}: False{}
    case BSX.Tag{name,_,_,_,_,+attrs,children} <> rest:
      +path = Text.value_or(List.head(&2,String,String.split(attr(attrs,source,"action"),'?')),"")
      (String.eq(String.to_lower(name),"form") && String.eq(String.to_lower(attr(attrs,source,"method")),"post") && String.eq(path,route)) ||
        owns(children,source,route) || owns(rest,source,route)
    case BSX.Hole{_,_,_,nodes} <> rest: owns(nodes,source,route) || owns(rest,source,route)
    case _ <> rest: owns(rest,source,route)

def matches(parsed: BSX.Parsed, source: String, route: String) -> Bool:
  match parsed:
    case BSX.Parsed{nodes,_}: owns(nodes,source,route)
    case _: False{}

def contains_form(+code: String, +route: String) -> Bool:
  Lex.select(Bool,String.contains(code,route),_ =>
    matches(BSX.parse(BSX.BendCode{0n,0n,True{},False{}},Lex.Cursor{code,0n}),code,route),_ => False{})

# Select by the typed form action and by calls from the GET, independently
# of the names or declaration order of the two HTML functions.
def candidates(items: List<&2,D.Function>, +marker: String, +alias: String, +source: String,
               +route: String, +caller: String, +captures: List<&2,String>) -> List<&2,Text.Field>:
  match items:
    case Nil{}: []
    case +item <> rest:
      D.Function{_,_,+name,result,+params} = item
      +tail = candidates(rest,marker,alias,source,route,caller,captures)
      +lang = localized(params)
      +arity = List.length(&2,Text.Field,params)
      +valid = String.ends_with(result,".Html") && String.contains(last_type(params),marker) &&
        Nat.is_eq(arity,Nat.add(List.length(&2,String,captures),Text.choose(Nat,lang,2n,1n)))
      Lex.select(List<&2,Text.Field>,valid,_ =>
        +code = body(Some{item},source)
        +fits = Lex.select(Bool,String.is_empty(route),_ => String.is_empty(caller) || String.contains(caller,name ++ "("),
          _ => contains_form(code,route))
        +call = alias ++ "." ++ name ++ "(" ++ Text.choose(String,lang,"locale,","") ++ String.join(List.append(&2,String,captures,["form"]),",") ++ ")"
        Text.choose(List<&2,Text.Field>,fits,Text.Field{name,call} <> tail,tail),_ => tail)

def unique(items: List<&2,Text.Field>, fallback: String) -> String:
  match items:
    case Text.Field{_,code} <> Nil{}: code
    case _: fallback

def page_views(pages: List<&2,Page>, +op: String, +route: String) -> List<&2,Text.Field>:
  match pages:
    case Nil{}: []
    case Page{path,_,+alias,+source,+functions} <> rest:
      +tail = page_views(rest,op,route)
      +marker = "." ++ op ++ "View<"
      +part = unique(candidates(functions,marker,alias,source,route,"",[]),"")
      Lex.select(List<&2,Text.Field>,String.is_empty(part),_ => tail,_ =>
        +caller = D.mask(Lex.Cursor{body(lookup(functions,"action"),source),0n})
        +page = unique(candidates(functions,marker,alias,source,"",caller,[]),part)
        Text.Field{path,Text.choose(String,String.eq(page,part),page,
          "Form.choose_page(wire,_ => " ++ part ++ ",_ => " ++ page ++ ")")} <> tail)

def by_origin(xs: List<&2,Text.Field>, fallback: String) -> String:
  match xs:
    case Nil{}: fallback
    case Text.Field{path,code} <> rest:
      "Form.from_page(wire," ++ String.quote(path) ++ ",_ => " ++ code ++ ",_ => " ++ by_origin(rest,fallback) ++ ")"

def selected(views: List<&2,Text.Field>, route: String, fallback: String) -> String:
  match views:
    case Nil{}: fallback
    case Text.Field{_,code} <> Nil{}: code
    case +items: by_origin(items,Text.value_or(Text.lookup(items,route),fallback))

def find_import(entry: Maybe<&2,Text.Field>, alias: String, +fallback: String) -> String:
  match entry:
    case Some{Text.Field{name,path}}: Text.choose(String,String.eq(name,alias),path,fallback)
    case None{}: fallback

def lookup_import(lines: List<&2,String>, +alias: String) -> String:
  match lines:
    case Nil{}: ""
    case line <> rest: find_import(Source.import_line(line),alias,lookup_import(rest,alias))

# Only the slot after the context can request negotiation. A path capture
# called format or an unrelated schema called Representation must stay data.
def representation_type(parts: String & String, source: String) -> Bool:
  (alias,name) = parts
  +module = lookup_import(String.lines(source),alias)
  String.eq(name,"Representation") && String.starts_with(module,"bend-web-framework@") &&
    (String.ends_with(module,"/Accept.bend") || String.ends_with(module,"/Contract.bend"))

def representation(params: List<&2,Text.Field>, source: String) -> Bool:
  match params:
    case _ <> Text.Field{_,kind} <> _: representation_type(Text.split_first(kind,'.'),source)
    case _: False{}

def context_type(parts: String & String, source: String) -> String:
  (alias,+name) = parts
  +module = lookup_import(String.lines(source),alias)
  Lex.select(String,String.starts_with(module,"bend-web-framework@"),_ =>
    Lex.select(String,String.ends_with(module,"/Controller.bend") && List.contains(~String,~String.eq,["Config","Context","SignedIn"],name),
      _ => "Controller." ++ name,
      _ => Text.choose(String,String.ends_with(module,"/Contract.bend") && String.eq(name,"Visitor"),"Contract.Visitor","")),
    _ => "")

# Only the final body parameter can request the complete form submission.
def submission_type(parts: String & String, source: String) -> Bool:
  (alias, +name) = parts
  +module = lookup_import(String.lines(source),alias)
  String.starts_with(module,"bend-web-framework@") && String.ends_with(module,"/Form.bend") &&
    String.starts_with(name,"Submission<") && String.ends_with(name,">")

# Include view types in the dispatch cache key. A GET can host several
# operations, including a POST at a different path.
def view_types(params: List<&2,Text.Field>) -> List<&2,Json.Json>:
  match params:
    case Nil{}: []
    case Text.Field{_,kind} <> rest:
      +op = form_name(kind)
      +tail = view_types(rest)
      Text.choose(List<&2,Json.Json>,String.is_empty(op),tail,Json.Str{op} <> tail)

def views(items: List<&2,D.Function>) -> List<&2,Json.Json>:
  match items:
    case Nil{}: []
    case D.Function{_,_,name,result,+params} <> rest:
      +tail = views(rest)
      Lex.select(List<&2,Json.Json>,String.eq(name,"action"),_ =>
        List.append(&2,Json.Json,view_types(params),tail),_ =>
        +op = form_name(last_type(params))
        Text.choose(List<&2,Json.Json>,String.ends_with(result,".Html") && Bool.not(String.is_empty(op)),Json.Str{op} <> tail,tail))

def dispatch_params(+params: List<&2,Text.Field>, +source: String, forms: List<&2,Json.Json>) -> Json.Json:
  match params:
    case Text.Field{_,kind} <> _:
      Json.Obj{[("context",Json.Str{context_type(Text.split_first(kind,'.'),source)}),
        ("format",Json.Boolean{representation(params,source)}),
        ("submission",Json.Boolean{submission_type(Text.split_first(last_type(params),'.'),source)}),("views",Json.Arr{forms})]}
    case _: Json.Obj{[]}

def dispatch_action(fn: Maybe<&2,D.Function>, source: String, forms: List<&2,Json.Json>) -> Json.Json:
  match fn:
    case Some{D.Function{_,_,_,_,+params}}:
      dispatch_params(List.drop(&2,Text.Field,params,Text.choose(Nat,localized(params),1n,0n)),source,forms)
    case None{}: Json.Obj{[]}

def dispatch(+source: String) -> Json.Json:
  Lex.select(Json.Json,String.contains(source,"action"),_ =>
    +items = declarations(source)
    dispatch_action(lookup(items,"action"),source,views(items)),_ => Json.Obj{[]})

def action_dispatch(+path: String) -> IO(Json.Json):
  do IO<Json.Json>:
    exists : Bool <- Host.is_file(path)
    Lex.select(IO(Json.Json),exists,_ =>
      do IO<Json.Json>:
        source : String <- SourceText.read(path,"Invalid UTF-8 in " ++ path)
        return dispatch(source),
      _ => do IO<Json.Json>: return Json.Obj{[]})

def qualified(parts: String & String, source: String, path: String, dir: String, +op: String) -> Link:
  (+alias,+name) = parts
  +target = lookup_import(String.lines(source),alias)
  +module = "Rules" ++ op
  +relative = Paths.relative(dir,Source.normalize(Host.parent(path) ++ "/" ++ target))
  Text.choose(Link,String.is_empty(name),Link{"","Action" ++ op ++ "." ++ alias,""},
    Text.choose(Link,String.ends_with(target,"/Gen/Types.bend"),Link{"","Api." ++ name,""},
      Link{"import " ++ relative ++ " as " ++ module ++ "\n",module ++ "." ++ name,""}))

def family(start: Maybe<&2,D.Function>, +source: String, +path: String, +dir: String, +op: String) -> Link:
  match start:
    case None{}: Link{"","Api.no_" ++ op ++ "_errors",""}
    case Some{D.Function{_,end,_,_,_}}:
      +signature = Text.value_or(List.head(&2,String,String.split(String.drop(source,end),':')),"")
      +parts = String.split(signature,'(')
      +param = String.trim(Text.value_or(List.head(&2,String,String.split(Text.value_or(List.head(&2,String,List.drop(&2,String,parts,2n)),""),')')),""))
      Lex.select(Link,String.is_empty(param),_ => Link{"","Api.no_" ++ op ++ "_errors",""},
        _ => qualified(Text.split_first(param,'.'),source,path,dir,op))

def message_in(items: List<&2,D.Function>, +op: String, +alias: String) -> String:
  match items:
    case Nil{}: ""
    case D.Function{_,_,name,result,+params} <> rest:
      Lex.select(String,String.ends_with(result,".Message") && String.contains(last_type(params),"." ++ op ++ "Issue<"),
        _ => alias ++ "." ++ name,_ => message_in(rest,op,alias))

def messages(pages: List<&2,Page>, +op: String) -> String:
  match pages:
    case Nil{}: ""
    case Page{_,_,alias,_,functions} <> rest:
      +found = message_in(functions,op,alias)
      Lex.select(String,String.is_empty(found),_ => messages(rest,op),_ => found)

def form_action(params: List<&2,Text.Field>, +action: String) -> String:
  match params:
    case _ <> Text.Field{_,kind} <> _:
      Text.choose(String,String.ends_with(kind,".Representation"),"ctx => " ++ action ++ "(ctx,format)",action)
    case _: action

def bind(+fn: Maybe<&2,D.Function>, +path: String, +op: String, +source: String, +items: List<&2,D.Function>,
         +pages: List<&2,Page>, +route: String, dir: String, +html_enabled: Bool, +json_enabled: Bool, indexed: Bool) -> IO(Link):
  match fn:
    case None{}: IO.die(Link,1,path ++ ": missing action")
    case Some{D.Function{_,+end,_,_,params}}:
      +alias = "Action" ++ op
      +validation = lookup(items,"validate")
      +result = returns_result(source,end,op)
      +link = family(Text.choose(Maybe<&2,D.Function>,result,fn,validation),source,path,dir,op)
      imports = import_text(link)
      +e = expression(link)
      +validate = Text.choose(String,Maybe.is_some(&2,D.Function,validation),alias ++ ".validate","Api.default_" ++ op ++ "(~" ++ e ++ ")")
      +act = form_action(params,alias ++ ".action")
      +accept = Text.choose(String,result,act,"Api.accept_" ++ op ++ "(~" ++ e ++ "," ++ Text.choose(String,indexed,"format,","") ++ act ++ ")")
      +gets = injected(pages,op)
      +duplicate = duplicate_get(gets,op)
      +rerun = Bool.not(List.is_empty(&2,Page,gets))
      +views = Lex.select(List<&2,Text.Field>,rerun,_ => [],_ => page_views(pages,op,route))
      +marker = "." ++ op ++ "View<"
      +captures = Params.arguments(Nat.sub(List.length(&2,String,String.split(route,'{')),1n),0)
      +scoped = unique(candidates(items,marker,alias,source,"","",captures),"")
      +capture = Bool.not(rerun) && Bool.not(String.is_empty(scoped)) && Bool.not(List.is_empty(&2,String,captures)) && List.is_empty(&2,Text.Field,views)
      +direct = Text.choose(String,capture,scoped,unique(candidates(items,marker,alias,source,"","",[]),""))
      +prefix = Text.choose(String,capture,"+" ++ String.join(captures," => +") ++ " => ","")
      +suffix = Text.choose(String,capture,"(" ++ String.join(captures,",") ++ ")","")
      +view = selected(views,route,direct)
      +local = message_in(items,op,alias)
      +message = Text.choose(String,String.is_empty(local),messages(pages,op),local)
      +problems = "Api.issues_" ++ op ++ "(~" ++ e ++ ",form)"
      +issue = "Api." ++ op ++ "Issue<" ++ e ++ ">"
      +fields = "Api.values_" ++ op ++ "(~" ++ e ++ ",form),Form.invalid_names(~" ++ issue ++ "," ++ problems ++ ")"
      +html = Lex.select(String,rerun,_ =>
        "Api.FormPage{PageRouter.submitted(config,wire," ++ String.quote(pattern(route)) ++ ",[" ++ String.join(target_patterns(gets),",") ++
          "]," ++ fields ++ ",[" ++ String.join(get_endpoints(gets,op),",") ++ "])}",_ =>
        "Api.InlineForm{Form.markup(wire," ++ view ++ "," ++ fields ++ ")}")
      +api = "Api.InlineForm{Form.ValidationJson{Form.json_errors(~" ++ issue ++ ",~Messages.Message,~" ++ message ++ ",~Messages.message_code,~Messages.Locale,~Messages.translate,locale," ++ problems ++ ")}}"
      +render = Text.choose(String,json_enabled,Text.choose(String,html_enabled,"Api.form_output(json,_ => " ++ api ++ ",_ => " ++ html ++ ")",api),html)
      +initial = Text.choose(String,rerun,"def initial_" ++ op ++ "() -> Api." ++ op ++ "View<" ++ e ++ ">:\n  Api.empty_" ++ op ++ "(~" ++ e ++ ")\n\n","")
      +ambiguous = Nat.is_gt(List.length(&2,Text.Field,views),1n) && Bool.not(Maybe.is_some(&2,String,Text.lookup(views,route))) && String.is_empty(direct)
      +problem = Text.choose(String,Bool.not(String.is_empty(duplicate)),": GET " ++ duplicate ++ " accepts " ++ op ++ "View more than once",
        Text.choose(String,json_enabled && String.is_empty(message),": JSON validation requires a function from " ++ op ++ "Issue to GenMessages.Message",
        Text.choose(String,html_enabled && Bool.not(rerun) && (ambiguous || String.is_empty(view)),": expected a typed GET action, a POST form in a GET page or an explicit " ++ op ++ "View renderer","")))
      Lex.select(IO(Link),Bool.not(String.is_empty(problem)),_ => IO.die(Link,1,path ++ problem),_ =>
        do IO<Link>:
          return Link{imports,prefix ++ "Api.bind_" ++ op ++ "(~" ++ e ++ "," ++ validate ++ ",\n      config => +wire => json => +form => " ++ render ++ ",\n      +format => " ++ accept ++ ")" ++ suffix,initial})

def binding(+path: String, op: String, pages: List<&2,Page>, route: String, dir: String, html_enabled: Bool, json_enabled: Bool, indexed: Bool) -> IO(Link):
  do IO<Link>:
    +source : String <- SourceText.read(path,"Invalid UTF-8 in " ++ path)
    +items : List<&2,D.Function> = declarations(source)
    bind(lookup(items,"action"),path,op,source,items,pages,route,dir,html_enabled,json_enabled,indexed)
