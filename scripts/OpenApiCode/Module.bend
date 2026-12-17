import Base
import ./Embedded.bend as Embedded
import ./Parameters.bend as Params
import ./Routes.bend as Routes
import ./Enums.bend as Enums
import ./Bindings.bend as Bindings
import ./Live.bend as Live
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Destination is Data:
  Destination{tag: String, branch: String, helper: String}

type Operation is Data:
  Operation{source: String, target: Maybe<&2, Destination>, handler: Bindings.Adapter, mcp: Json.Json}

type Column is Data:
  Source{}
  Variant{}
  Location{}
  Helper{}
  Handler{}
  Tag{}
  Branch{}
  Endpoint{}
  Tool{}

def destination(+name: String, +params: List<&2, Params.Parameter>) -> Destination:
  +tag = "To" ++ Routes.uppercase_first(name)
  +args = String.join(Params.arguments(List.length(&2, Params.Parameter, params), 0), ", ")
  +signature = String.join(Params.declaration(params, 0), ", ")
  Destination{"  " ++ tag ++ "{" ++ signature ++ "}",
    "    case " ++ tag ++ "{" ++ args ++ "}: url_" ++ name ++ "(" ++ args ++ ")",
    "def target_" ++ name ++ "(" ++ signature ++ ") -> Destination:\n  " ++ tag ++ "{" ++ args ++ "}"}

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
         Json.Str{reply} <> Json.Str{access} <> Json.Boolean{htmx} <> +body <> Json.Boolean{indexed} <> Json.Boolean{negotiated} <> mcp <> Nil{}}:
      do Result<&2, &2, String, Operation>:
        +captures : List<&2, Params.Parameter> <- Params.all(path_params)
        +query : List<&2, Params.Parameter> <- Params.all(query_params)
        +headers : List<&2, Params.Parameter> <- Params.all(header_params)
        +form : Maybe<&2, List<&2, Params.Parameter>> <- optional_form(form_params)
        mode : Bindings.Access <- Bindings.access(access)
        +controls : Json.Json = Doc.get(body,"live")
        +live : Bool = Doc.exists(controls)
        +fields : List<&2,Params.Parameter> = Maybe.default(&2,List<&2,Params.Parameter>,form,[])
        +entity : Bindings.Body <- Bindings.body(Text.choose(Json.Json,live,Doc.get(body,"body"),body))
        code : String = Routes.urls(name, path, captures, query) ++ "\n\n" ++
          Routes.routes(name, method, path, captures, query, headers, form, closed, Bool.not(String.is_empty(component))) ++
          form_alias(form, component, Routes.record_type(name, "Body"), closed) ++
          Lex.select(String,live,_ => "\n\n" ++ Live.prepare(name,Routes.uppercase_first(name),Bindings.live_name(entity),fields,controls),_ => "")
        target : Maybe<&2, Destination> = Text.choose(Maybe<&2, Destination>, String.eq(method, "GET"),
          Some{destination(name, List.append(&2, Params.Parameter, captures, query))}, None{})
        return Operation{code, target, Bindings.adapter(method, name, reply, mode, entity, captures, htmx, indexed, negotiated,
          Bool.not(List.is_empty(&2, Params.Parameter, query)), Bool.not(List.is_empty(&2, Params.Parameter, headers)),body,fields,closed), mcp}
    case _: Fail{"Invalid OpenAPI operation descriptor"}

def operations(items: List<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Operation>>:
  match items:
    case Nil{}: Done{[]}
    case item <> rest:
      do Result<&2, &2, String, List<&2, Operation>>:
        op : Operation <- operation(item)
        tail : List<&2, Operation> <- operations(rest)
        return op <> tail

def tool(metadata: Json.Json, endpoint: String) -> String:
  match metadata:
    case Json.Null{}: ""
    case +value:
      name = Doc.text(Doc.get(Doc.get(value, "tool"), "name"))
      "Mcp.McpOperation{" ++ String.quote(name) ++ ", " ++ String.quote(JsonIO.encode(value)) ++ ", " ++ endpoint ++ "}"

def column_value(column: Column, target: Maybe<&2, Destination>, source: String, handler: Bindings.Adapter, mcp: Json.Json) -> String:
  match column target handler:
    case Source{} _ _: source
    case Variant{} Some{Destination{variant, _, _}} _: variant
    case Location{} Some{Destination{_, location, _}} _: location
    case Helper{} Some{Destination{_, _, helper}} _: helper
    case Handler{} _ Bindings.Adapter{body, _, _, _, _}: body
    case Tag{} _ Bindings.Adapter{_, tag, _, _, _}: tag
    case Branch{} _ Bindings.Adapter{_, _, branch, _, _}: branch
    case Endpoint{} _ Bindings.Adapter{_, _, _, endpoint, _}: endpoint
    case Tool{} _ Bindings.Adapter{_, _, _, _, endpoint}: tool(mcp, endpoint)
    case _ _ _: ""

def select(op: Operation, column: Column) -> String:
  match op:
    case Operation{source, target, handler, mcp}: column_value(column, target, source, handler, mcp)

def collect(ops: List<&2, Operation>, +column: Column) -> List<&2, String>:
  match ops:
    case Nil{}: []
    case op <> rest:
      +value = select(op, column)
      +tail = collect(rest, column)
      Text.choose(List<&2, String>, String.is_empty(value), tail, value <> tail)

def destinations(+ops: List<&2, Operation>, +redirects: Bool) -> Result<&2, &2, String, String>:
  +variants = collect(ops, Variant{})
  Lex.select(Result<&2, &2, String, String>, List.is_empty(&2, String, variants),
    _ => Text.choose(Result<&2, &2, String, String>, redirects, Fail{"A 303 redirect needs a GET destination in the contract"}, Done{""}),
    _ => Done{"type Destination is Data:\n" ++ String.join(variants, "\n") ++
      "\n\ndef location(target: Destination) -> String:\n  match target:\n" ++ String.join(collect(ops, Location{}), "\n") ++
      Text.choose(String,redirects,"\n\ndef redirect_to(target: Destination) -> Contract.Redirect<Destination>:\n  Contract.To{target}","") ++
      "\n\n" ++ String.join(collect(ops, Helper{}), "\n\n")})

def mcp_bindings(tools: List<&2, String>, title: String, version: String) -> String:
  match tools:
    case Nil{}: ""
    case items:
      "\n\ndef mount_mcp_with(~L: Data, ~handler: @+l: L -> @op: Operation -> Handler(op), +locale: L) -> Router.Endpoint:\n  Mcp.endpoint(" ++
        "[" ++ String.join(items, ",\n    ") ++ "], " ++ title ++ ", " ++ version ++ ")\n\ndef mount_mcp(~handler: @op: Operation -> Handler(op)) -> Router.Endpoint:\n  mount_mcp_with(~Unit,~(+_ => handler),Unit{})"

def bindings(+ops: List<&2, Operation>, title: String, version: String) -> String:
  match ops:
    case Nil{}: ""
    case _:
      +handlers = String.join(collect(ops, Handler{}), "\n\n")
      +mount : String = "(~L: Data, ~handler: @+l: L -> @op: Operation -> Handler(op)"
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
      Text.choose(String,String.contains(handlers,"finish_array_form("),Live.support() ++ "\n\n","") ++ handlers ++ "\n\ntype Operation is Data:\n" ++ String.join(collect(ops, Tag{}), "\n") ++
      "\n\ndef Handler(op: Operation) -> Type:\n  match op:\n" ++ String.join(collect(ops, Branch{}), "\n") ++
      "\n\ndef mount_pages_with" ++ mount ++ ", ~wrap: @+l: L -> String -> " ++ Bindings.wrapper() ++ ", +locale: L) -> List<&1, Router.Endpoint>:\n  [" ++
      String.join(collect(ops, Endpoint{}), ",\n   ") ++ "]\n\ndef mount_with" ++ mount ++ ", +locale: L) -> List<&1, Router.Endpoint>:\n" ++
      "  mount_pages_with(~L, ~handler, ~(+_ => _ => pass_page), locale)\n\ndef mount(~handler: @op: Operation -> Handler(op)) -> List<&1, Router.Endpoint>:\n  mount_with(~Unit,~(+_ => handler),Unit{})" ++ mcp_bindings(collect(ops, Tool{}), title, version)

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

def body(input: List<&2, Json.Json>, +split: Bool) -> Result<&2, &2, String, String>:
  match input:
    case Json.Arr{definitions} <> Json.Arr{forms} <> Json.Arr{actions} <> Json.Arr{families} <> Json.Boolean{redirects} <> Json.Str{title} <> Json.Str{version} <> Nil{}:
      do Result<&2, &2, String, String>:
        named : List<&2, String> <- records(forms)
        +ops : List<&2, Operation> <- operations(actions)
        targets : String <- destinations(ops, redirects)
        return String.join(nonempty([String.join(Doc.strings(definitions), "\n\n"), String.join(named, "\n\n"),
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
