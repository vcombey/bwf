import Base
import ./Access.bend as Access
import ./Embedded.bend as Embedded
import ./Parameters.bend as Params
import ./Routes.bend as Routes
import ./Enums.bend as Enums
import ./Bindings.bend as Bindings
import ./Live.bend as Live
import ../Tooling/Document.bend as Doc
import ../Tooling/Names.bend as Names
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Destination is Data:
  Destination{tag: String, branch: String}

type Operation is Data:
  Operation{source: String, target: Maybe<&2, Destination>, request: Maybe<&2, Destination>, handler: Bindings.Adapter, mcp: Json.Json, live: Bool, visitor_write: Bool}

type Column is Data:
  Source{}
  Variant{request: Bool}
  Location{request: Bool}
  Handler{}
  Tag{}
  Branch{}
  Endpoint{}
  Tool{declaration: Bool}

def destination(prefix: String, name: String, path: String, +captures: List<&2, Params.Parameter>, +query: List<&2, Params.Parameter>) -> Destination:
  +tag = prefix ++ Routes.uppercase_first(name)
  +params = List.append(&2, Params.Parameter, captures, query)
  args = String.join(Params.arguments(List.length(&2, Params.Parameter, params), 0), ", ")
  signature = String.join(Params.declaration(params, 0), ", ")
  base = String.join(Routes.expressions(Routes.path_segments(path), captures), " ++ ")
  body = Routes.url_body(query, List.length(&2, Params.Parameter, captures), base)
  Destination{"  " ++ tag ++ "{" ++ signature ++ "}",
    "    case " ++ tag ++ "{" ++ args ++ "}:\n" ++ body}

def aliases(params: List<&2, Params.Parameter>, +component: String, +alias: String) -> String:
  match params:
    case Nil{}: ""
    case Params.Parameter{label, _, +kind, encoder, decoder, _, _, _} <> rest:
      +suffix = Routes.uppercase_first(label)
      +old = alias ++ suffix
      Text.choose(String, String.eq(kind, component ++ suffix) && Bool.not(String.eq(kind, old)),
        "\n\ndef " ++ old ++ "() -> Data:\n  " ++ kind ++
        "\n\ndef encode_" ++ old ++ "(v: " ++ kind ++ ") -> String:\n  " ++ encoder ++ "(v)" ++
        "\n\ndef decode_" ++ old ++ "(s: String) -> " ++ Routes.result(kind) ++ ":\n  " ++ decoder ++ "(s)", "") ++
        aliases(rest, component, alias)

def form_alias(form: Maybe<&2, List<&2, Params.Parameter>>, +component: String, +alias: String, closed: Bool) -> String:
  match form:
    case None{}: ""
    case Some{+fields}:
      Lex.select(String, String.is_empty(component) || String.eq(component, alias), _ => "", _ =>
        "\n\n" ++ Routes.record(alias, fields, closed, False{}) ++ aliases(fields, component, alias))

def optional_form(value: Json.Json) -> Result<&2, &2, String, Maybe<&2, List<&2, Params.Parameter>>>:
  match value:
    case Json.Null{}: Done{None{}}
    case Json.Arr{params}:
      do Result<&2, &2, String, Maybe<&2, List<&2, Params.Parameter>>>:
        fields : List<&2, Params.Parameter> <- Params.all(params)
        return Some{fields}
    case _: Fail{"Invalid OpenAPI form descriptor"}

def operation(input: Json.Json) -> Result<&2, &2, String, Operation>:
  match input:
    case Json.Arr{Json.Str{+name} <> Json.Str{+method} <> Json.Str{+path} <> Json.Arr{path_params} <> Json.Arr{query_params} <>
         Json.Arr{header_params} <> form_params <> Json.Boolean{+closed} <> Json.Str{+component} <>
         Json.Str{reply} <> Json.Str{access} <> Json.Boolean{html} <> +body <> Json.Boolean{indexed} <> Json.Boolean{negotiated} <> mcp <> Nil{}}:
      do Result<&2, &2, String, Operation>:
        +captures : List<&2, Params.Parameter> <- Params.all(path_params)
        +query : List<&2, Params.Parameter> <- Params.all(query_params)
        +headers : List<&2, Params.Parameter> <- Params.all(header_params)
        +form : Maybe<&2, List<&2, Params.Parameter>> <- optional_form(form_params)
        +mode : Access.Mode <- Access.parse(access)
        +controls : Json.Json = Doc.get(body,"live")
        +live : Bool = Doc.exists(controls)
        +fields : List<&2,Params.Parameter> = Maybe.default(&2,List<&2,Params.Parameter>,form,[])
        +entity : Bindings.Body <- Bindings.body(Text.choose(Json.Json,live,Doc.get(body,"body"),body))
        code : String = Routes.routes(name, method, path, captures, query, headers, form, closed, Bool.not(String.is_empty(component))) ++
          form_alias(form, component, Routes.record_type(name, "Body"), closed) ++
          Lex.select(String,live,_ => "\n\n" ++ Live.prepare(name,Routes.uppercase_first(name),Bindings.live_name(entity),fields,controls),_ => "")
        +get : Bool = String.eq(method, "GET")
        target : Maybe<&2, Destination> = Lex.select(Maybe<&2, Destination>, get,
          _ => Some{destination("To", name, path, captures, query)}, _ => None{})
        # GET forms supply their query through controls. Their bare action is
        # not a redirect destination when the operation requires a query.
        request : Maybe<&2, Destination> = Lex.select(Maybe<&2, Destination>, get && List.is_empty(&2, Params.Parameter, query),
          _ => None{}, _ => Some{destination("Submit", name, path, captures, Text.choose(List<&2, Params.Parameter>, get, [], query))})
        return Operation{code, target, request, Bindings.adapter(method, name, reply, mode, entity, captures, html, indexed, negotiated,
          Bool.not(List.is_empty(&2, Params.Parameter, query)), Bool.not(List.is_empty(&2, Params.Parameter, headers)),body,fields,closed), mcp, live, Access.visitor(mode) && Bindings.mutation(method)}
    case _: Fail{"Invalid OpenAPI operation descriptor"}

def operations(items: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Operation>>:
  match items:
    case Nil{}: Done{[]}
    case item <> rest:
      do Result<&2, &2, String, List<&2, Operation>>:
        op : Operation <- operation(item)
        tail : List<&2, Operation> <- operations(rest)
        return op <> tail

def tool(metadata: Json.Json, endpoint: String, declaration: Bool) -> String:
  match metadata:
    case Json.Null{}: ""
    case +value:
      +name = Doc.text(Doc.get(Doc.get(value, "tool"), "name"))
      +tag = "Mcp" ++ Names.first_upper(Names.identifier(name)) ++ "{}"
      Text.choose(String,declaration,"  " ++ tag,
        "    case " ++ tag ++ " <> rest: Mcp.McpOperation{" ++ String.quote(name) ++ ", " ++ String.quote(JsonIO.encode(value)) ++ ", " ++ endpoint ++ "} <> mcp_tools(~L,~handler,locale,rest)")

def part(value: Maybe<&2, Destination>, variant: Bool) -> String:
  match value:
    case None{}: ""
    case Some{Destination{tag, branch}}: Text.choose(String, variant, tag, branch)

def select(op: Operation, column: Column) -> String:
  Operation{source, target, request, handler, mcp, _, _} = op
  Bindings.Adapter{body, tag, branch, endpoint, tool_endpoint} = handler
  match column:
    case Source{}: source
    case Variant{submit}: part(Text.choose(Maybe<&2, Destination>, submit, request, target), True{})
    case Location{submit}: part(Text.choose(Maybe<&2, Destination>, submit, request, target), False{})
    case Handler{}: body
    case Tag{}: tag
    case Branch{}: branch
    case Endpoint{}: endpoint
    case Tool{declaration}: tool(mcp, tool_endpoint, declaration)

def collect(ops: List<&2, Operation>, +column: Column) -> List<&2, String>:
  match ops:
    case Nil{}: []
    case op <> rest:
      +value = select(op, column)
      +tail = collect(rest, column)
      Text.choose(List<&2, String>, String.is_empty(value), tail, value <> tail)

def renderer(+ops: List<&2, Operation>, +submit: Bool, +kind: String, name: String) -> String:
  +variants = collect(ops, Variant{submit})
  Lex.select(String, List.is_empty(&2, String, variants), _ => "", _ =>
      "type " ++ kind ++ " is Data:\n" ++ String.join(variants, "\n") ++
      "\n\ndef " ++ name ++ "(target: " ++ kind ++ ") -> String:\n  match target:\n" ++
      String.join(collect(ops, Location{submit}), "\n"))

def destinations(+ops: List<&2, Operation>, +redirects: Bool) -> Result<&2, &2, String, String>:
  +get = renderer(ops, False{}, "Destination", "location")
  submit = renderer(ops, True{}, "RequestUrl", "request_url")
  Lex.select(Result<&2, &2, String, String>, redirects && String.is_empty(get),
    _ => Fail{"A 303 redirect needs a GET destination in the contract"},
    _ => Done{get ++ Text.choose(String,redirects,"\n\ndef redirect_to(target: Destination) -> Contract.Redirect<Destination>:\n  Contract.To{target}","") ++
      "\n\n" ++ submit})

def mcp_bindings(ops: List<&2,Operation>, declarations: List<&2,String>, title: String, version: String) -> String:
  match declarations:
    case Nil{}: ""
    case tags:
      +args : String = "(~L: Data, ~handler: @+l: L -> @op: Operation -> Handler(op), +locale: L, tools: List<&2,McpTool>)"
      "\n\ntype McpTool is Data:\n" ++ String.join(tags,"\n") ++
      "\n\ndef mcp_tools" ++ args ++ " -> List<&1,Mcp.ExposedTool>:\n  match tools:\n    case Nil{}: []\n" ++
      String.join(collect(ops,Tool{False{}}),"\n") ++
      "\n\ndef mount_mcp_with" ++ args ++ " -> Router.Endpoint:\n  Mcp.endpoint(mcp_tools(~L,~handler,locale,tools), " ++ title ++ ", " ++ version ++ ")\n" ++
      "\ndef mount_mcp(~handler: @op: Operation -> Handler(op), tools: List<&2,McpTool>) -> Router.Endpoint:\n  mount_mcp_with(~Unit,~(+_ => handler),Unit{},tools)"

def visitor_write(op: Operation) -> Bool:
  Operation{_, _, _, _, _, _, needed} = op
  needed

def bindings(+ops: List<&2, Operation>, title: String, version: String) -> String:
  match ops:
    case Nil{}: ""
    case _:
      handlers = String.join(collect(ops, Handler{}), "\n\n")
      +mount : String = "(~L: Data, ~handler: @+l: L -> @op: Operation -> Handler(op)"
      "def without_preview(header: Maybe<&2, String>, next: Unit -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
      "  match header:\n" ++
      "    case None{}: next(Unit{})\n" ++
      "    case Some{_}: IO.pure(Controller.Response, Controller.text(400, \"Unexpected BWF-Validate header\"))\n\n" ++
      # Explicit routers do not run Layout.apply. Materialize the requested
      # HTML here, before Controller can negotiate it as a framework error.
      "def explicit_page(response: Controller.Response) -> Controller.Response:\n  match response:\n" ++
      "    case Controller.WithStatus{status, Controller.FrameworkError{kind, fields, csrf}}:\n" ++
      "      Controller.WithStatus{status, Controller.Page{ErrorPage.view(ErrorPage.defaults(), kind), fields, csrf}}\n" ++
      "    case other: other\n\n" ++
      "def pass_page(ctx: Maybe<&2, Controller.Context>, wire: Http.Request, call: IO(Controller.Response)) -> IO(Controller.Response):\n" ++
      "  do IO<Controller.Response>:\n    response : Controller.Response <- call\n    return explicit_page(response)\n\n" ++
      "def signed_in_context(config: Controller.Config, user: Controller.SignedIn) -> Controller.Context:\n" ++
      "  Controller.SignedIn{_, _, session} = user\n  Controller.Context{config, session}\n\n" ++
      Lex.select(String,List.any(~&2,~Operation,~visitor_write,ops),_ => Bindings.visitor_write(),_ => "") ++
      handlers ++ "\n\ntype Operation is Data:\n" ++ String.join(collect(ops, Tag{}), "\n") ++
      "\n\ndef Handler(op: Operation) -> Type:\n  match op:\n" ++ String.join(collect(ops, Branch{}), "\n") ++
      "\n\ndef mount_pages_with" ++ mount ++ ", ~wrap: @+l: L -> String -> " ++ Bindings.wrapper() ++ ", +locale: L) -> List<&1, Router.Endpoint>:\n  [" ++
      String.join(collect(ops, Endpoint{}), ",\n   ") ++ "]\n\ndef mount_with" ++ mount ++ ", +locale: L) -> List<&1, Router.Endpoint>:\n" ++
      "  mount_pages_with(~L, ~handler, ~(+_ => _ => pass_page), locale)\n\ndef mount(~handler: @op: Operation -> Handler(op)) -> List<&1, Router.Endpoint>:\n  mount_with(~Unit,~(+_ => handler),Unit{})" ++ mcp_bindings(ops, collect(ops,Tool{True{}}), title, version)

def records(items: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, String>>:
  match items:
    case Nil{}: Done{[]}
    case Json.Arr{Json.Str{name} <> Json.Arr{params} <> Json.Boolean{closed} <> Nil{}} <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        fields : List<&2, Params.Parameter> <- Params.all(params)
        tail : List<&2, String> <- records(rest)
        return Routes.form_record(name, fields, closed) <> tail
    case _: Fail{"Invalid named form descriptor"}

def nonempty(values: List<&2, String>) -> List<&2, String>:
  match values:
    case Nil{}: []
    case SNil{} <> rest: nonempty(rest)
    case s <> rest: s <> nonempty(rest)

def live_form(op: Operation) -> Bool:
  Operation{_, _, _, _, _, live, _} = op
  live

def body(input: List<&2, Json.Json>, +split: Bool) -> Result<&2, &2, String, String>:
  match input:
    case Json.Arr{definitions} <> Json.Arr{forms} <> Json.Arr{actions} <> Json.Arr{families} <> Json.Boolean{redirects} <> Json.Str{title} <> Json.Str{version} <> Nil{}:
      do Result<&2, &2, String, String>:
        named : List<&2, String> <- records(forms)
        +ops : List<&2, Operation> <- operations(actions)
        targets : String <- destinations(ops, redirects)
        return String.join(nonempty([String.join(Doc.strings(definitions), "\n\n"), String.join(named, "\n\n"),
          Lex.select(String, List.any(~&2, ~Operation, ~live_form, ops), _ => Live.support(), _ => ""),
          String.join(collect(ops, Source{}), "\n\n"), targets, String.join(Doc.strings(families), "\n\n"), bindings(ops, Text.choose(String,split,"BwfDocument.title()",String.quote(title)),
            Text.choose(String,split,"BwfDocument.version()",String.quote(version)))]), "\n\n")
    case _: Fail{"Invalid OpenAPI module descriptor"}

def imports(items: List<&2, Json.Json>) -> List<&2, String>:
  match items:
    case Json.Arr{Json.Str{name} <> Json.Str{path} <> Nil{}} <> rest: ("import " ++ path ++ " as " ++ name) <> imports(rest)
    case _: []

# Scan the generated source with bounded stack usage on both backends.
def source_lines(source: String, line: String, lines: List<&2, String>) -> List<&2, String>:
  match source:
    case SNil{}: List.reverse(&2, String, String.reverse(line) <> lines)
    case SCon{'\n', rest}: source_lines(rest, "", String.reverse(line) <> lines)
    case SCon{head, rest}: source_lines(rest, SCon{head, line}, lines)

def source(input: List<&2, Json.Json>, +split: Bool) -> Result<&2, &2, String, String>:
  match input:
    case Json.Arr{modules} <> Json.Str{document} <> Json.Arr{enums} <> rest:
      do Result<&2, &2, String, String>:
        +generated : String <- body(rest,split)
        types : List<&2, String> <- Enums.checked(Enums.scanned(source_lines(generated, "", []), False{}, [], []), enums)
        embedded : String = Lex.select(String,split,_ => "def document_json() -> String:\n  BwfDocument.document_json()",_ => Embedded.function(document))
        return "import Base\n" ++ String.join(nonempty([String.join(imports(modules), "\n\n"), embedded,
          String.join(types, "\n\n"), generated]), "\n\n") ++ "\n"
    case _: Fail{"Invalid OpenAPI module descriptor"}
