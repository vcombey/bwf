import Base
import ../OpenApiCode/Access.bend as Access
import ./Security.bend as Security
import ./Controller.bend as Controller
import ./Layouts.bend as Layouts
import ./FormMode.bend as FormMode
import ./Responses.bend as Responses
import ../OpenApiGraph/Methods.bend as Methods
import ../OpenApiCode/SchemaGraph.bend as Graph
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Names.bend as Names
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Action is Data:
  Action{id: String, name: String, verb: String, route: String, file: String, live: Bool, content: Json.Json, access: Maybe<&2, Access.Mode>, indexed: Bool}

def plain_char(+c: Char) -> Bool:
  Char.is_alpha(c) || Char.is_digit(c) || Char.is_eq(c, '_') || Char.is_eq(c, '-')

def plain_tail(text: String) -> Bool:
  match text:
    case SNil{}: True{}
    case SCon{c, rest}: plain_char(c) && plain_tail(rest)

def plain_segment(text: String) -> Bool:
  match text:
    case SCon{+c, rest}: (Char.is_alpha(c) || Char.is_eq(c, '_')) && plain_tail(rest)
    case SNil{}: False{}

def segment_name(+seg: String) -> Result<&2, &2, String, String>:
  Lex.select(Result<&2, &2, String, String>, String.starts_with(seg, "{") && String.ends_with(seg, "}"), _ =>
    +param = String.take(String.drop(seg, 1n), Nat.sub(String.length(seg), 2n))
    +folder = "_" ++ param
    Lex.select(Result<&2, &2, String, String>, Bool.not(String.is_empty(param)) && plain_segment(folder),
      _ => Done{folder}, _ => Fail{"Invalid path parameter segment " ++ seg ++ " for routes/"}), _ =>
    Lex.select(Result<&2, &2, String, String>, plain_segment(seg),
      _ => Done{seg}, _ => Fail{"Invalid path segment " ++ seg ++ " for routes/ (segments must start with a letter or _ and use letters, digits, _ or -)"}))

def route_segments(parts: List<&2, String>) -> Result<&2, &2, String, List<&2, String>>:
  match parts:
    case Nil{}: Done{[]}
    case SNil{} <> rest: route_segments(rest)
    case seg <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        head : String <- segment_name(seg)
        tail : List<&2, String> <- route_segments(rest)
        return head <> tail

def route_file(+raw_path: String, +verb: String) -> Result<&2, &2, String, String>:
  +method = String.to_lower(verb)
  do Result<&2, &2, String, String>:
    +segs : List<&2, String> <- route_segments(String.split(raw_path, '/'))
    return Text.choose(String, List.is_empty(&2, String, segs),
      "routes/" ++ method ++ ".bend",
      "routes/" ++ String.join(segs, "/") ++ "/" ++ method ++ ".bend")

def page_response(items: Doc.Fields, +doc: Json.Json) -> Bool:
  match items:
    case Nil{}: False{}
    case (_, response) <> rest:
      Doc.exists(Doc.get(Doc.get(FormMode.resolved(response,doc),"content"),"text/html")) || page_response(rest,doc)

def action(+raw_path: String, +verb: String, +spec: Json.Json, +doc: Json.Json) -> Result<&2, &2, String, Action>:
  +id = Doc.text(Doc.get(spec, "operationId"))
  +name = Names.first_upper(Names.identifier(id))
  Lex.select(Result<&2, &2, String, Action>, String.is_empty(id), _ => Fail{"Expected a nonempty operationId"}, _ =>
    do Result<&2, &2, String, Action>:
      +file : String <- route_file(raw_path, verb)
      _ : Unit <- Lex.select(Result<&2, &2, String, Unit>, List.contains(~String, ~String.eq, ["layout", "not_found", "error"], String.to_lower(verb)),
        _ => Fail{"Reserved view file " ++ file}, _ => Done{Unit{}})
      +live : Bool = FormMode.compatible(verb,spec,doc)
      content : Json.Json = Lex.select(Json.Json,live,_ => Doc.get(FormMode.resolved(Doc.get(Doc.get(spec,"responses"),"200"),doc),"content"),_ => Json.Null{})
      request : Json.Json = FormMode.resolved(Doc.get(spec, "requestBody"), doc)
      form : Bool = Doc.exists(Doc.get(Doc.get(request, "content"), "application/x-www-form-urlencoded"))
      policy : Access.Mode <- Security.policy(spec,doc)
      access : Access.Mode = Security.context(policy,"",form)
      page : Bool = page_response(Graph.object(Doc.get(spec,"responses")),doc)
      return Action{id, name, verb, raw_path, file, live,content,Text.choose(Maybe<&2, Access.Mode>,page,Some{access},None{}),live && Doc.exists(Responses.formats(Doc.get(spec,"responses"),doc,live))})

def operations(+raw_path: String, items: Doc.Fields, +doc: Json.Json) -> Result<&2, &2, String, List<&2, Action>>:
  match items:
    case Nil{}: Done{[]}
    case (verb, spec) <> rest:
      do Result<&2, &2, String, List<&2, Action>>:
        item : Action <- action(raw_path, verb, spec, doc)
        tail : List<&2, Action> <- operations(raw_path, rest, doc)
        return item <> tail

def path_item(node: Graph.Node) -> Doc.Fields:
  Graph.Node{_, item, _} = node
  Graph.object(item)

def actions(items: Doc.Fields, +doc: Json.Json, +legacy: Bool, +oas32: Bool) -> Result<&2, &2, String, List<&2, Action>>:
  match items:
    case Nil{}: Done{[]}
    case (raw_path, raw) <> rest:
      do Result<&2, &2, String, List<&2, Action>>:
        node : Graph.Node <- Graph.resolve(raw, doc, legacy, [], Json.Null{})
        here : Doc.Fields <- Methods.operations(path_item(node), oas32)
        head : List<&2, Action> <- operations(raw_path, here, doc)
        tail : List<&2, Action> <- actions(rest, doc, legacy, oas32)
        return List.append(&2, Action, head, tail)

def check_unique(items: List<&2, Action>, +seen: List<&2, String>) -> Result<&2, &2, String, Unit>:
  match items:
    case Nil{}: Done{Unit{}}
    case Action{_, _, _, _, +file, _, _, _, _} <> rest:
      Lex.select(Result<&2, &2, String, Unit>, List.contains(~String, ~String.eq, seen, file),
        _ => Fail{"Multiple OpenAPI operations map to the same route file " ++ file},
        _ => check_unique(rest, file <> seen))

def verb_file(name: String) -> Bool:
  List.contains(~String, ~String.eq,
    ["get.bend", "post.bend", "put.bend", "patch.bend", "delete.bend", "query.bend", "head.bend", "options.bend", "trace.bend"],
    name)

def view_file(name: String) -> Bool:
  List.contains(~String, ~String.eq, ["layout.bend", "not_found.bend", "error.bend"], name)

@unsafe
def walk_entries(entries: List<&2, String>, +dir: String, +rel: String) -> IO(List<&2, String>):
  match entries:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case +entry <> rest:
      +full = dir ++ "/" ++ entry
      +sub = rel ++ "/" ++ entry
      do IO<List<&2, String>>:
        is_f : Bool <- Host.is_file(full)
        head : List<&2, String> <- Lex.select(IO(List<&2, String>), is_f, _ =>
          do IO<List<&2, String>>:
            return Text.choose(List<&2, String>, view_file(entry) || verb_file(entry), [sub], []), _ =>
          walk_dir(full, sub))
        tail : List<&2, String> <- walk_entries(rest, dir, rel)
        return List.append(&2, String, head, tail)

@unsafe
def walk_dir(+dir: String, +rel: String) -> IO(List<&2, String>):
  do IO<List<&2, String>>:
    entries : List<&2, String> <- Host.directory_names(dir)
    walk_entries(List.sort(~String, ~String.is_le, entries), dir, rel)

def verbs(files: List<&2, String>) -> List<&2, String>:
  List.filter(~String, ~(path => verb_file(Paths.basename(path))), files)

def page_access(access: Maybe<&2,Access.Mode>, file: String) -> IO(Maybe<&2,Access.Mode>):
  match access:
    case Some{Access.Public{}}:
      do IO<Maybe<&2,Access.Mode>>:
        dispatch : Json.Json <- Controller.action_dispatch(file)
        return Some{Security.context(Access.Public{},Doc.text(Doc.get(dispatch,"context")),False{})}
    case other: do IO<Maybe<&2,Access.Mode>>: return other

def targets(items: List<&2, Action>, +dir: String) -> IO(List<&2, Layouts.Target>):
  match items:
    case Nil{}: do IO<List<&2, Layouts.Target>>: return []
    case Action{_, name, method, route, +file, _, _, access, _} <> rest:
      do IO<List<&2, Layouts.Target>>:
        context : Maybe<&2,Access.Mode> <- page_access(access,dir ++ "/" ++ file)
        tail : List<&2, Layouts.Target> <- targets(rest,dir)
        return Layouts.Target{name, String.to_upper(method), Layouts.pattern(route), file, context} <> tail

def expected_files(items: List<&2, Action>) -> List<&2, String>:
  match items:
    case Nil{}: []
    case Action{_, _, _, _, file, _, _, _, _} <> rest: file <> expected_files(rest)

def check_orphans(found: List<&2, String>, +expected: List<&2, String>, +contract: String) -> IO(Unit):
  match found:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case +file <> rest:
      Lex.select(IO(Unit), List.contains(~String, ~String.eq, expected, file),
        _ => check_orphans(rest, expected, contract),
        _ => IO.die(Unit, 1, "Unexpected route file " ++ file ++ " (not declared in " ++ contract ++ ")"))

def controller_imports(items: List<&2, Action>, +dir: String, +prefix: String) -> IO(String):
  match items:
    case Nil{}:
      do IO<String>:
        return ""
    case Action{id, +name, verb, route, +path, _, _, _, _} <> rest:
      do IO<String>:
        found : Bool <- Host.is_file(dir ++ "/" ++ path)
        Lex.select(IO(String), found, _ =>
          do IO<String>:
            tail : String <- controller_imports(rest, dir, prefix)
            return "import " ++ prefix ++ path ++ " as Action" ++ name ++ "\n" ++ tail,
          _ => IO.die(String, 1, "Operation " ++ id ++ " (" ++ verb ++ " " ++ route ++ "): route file not found at " ++ path))

def pages(items: List<&2,Action>, +dir: String) -> IO(List<&2,Controller.Page>):
  match items:
    case Nil{}:
      do IO<List<&2,Controller.Page>>:
        return []
    case Action{id,name,verb,route,+file,_,_, _, _} <> rest:
      do IO<List<&2,Controller.Page>>:
        +tail : List<&2,Controller.Page> <- pages(rest,dir)
        exists : Bool <- Lex.select(IO(Bool),String.eq(String.to_upper(verb),"GET"),_ => Host.is_file(dir ++ "/" ++ file),_ => do IO<Bool>: return False{})
        Lex.select(IO(List<&2,Controller.Page>),exists,_ =>
          do IO<List<&2,Controller.Page>>:
            +text : String <- Host.read(dir ++ "/" ++ file)
            return Controller.Page{route,Names.identifier(id),"Action" ++ name,text,Controller.declarations(text)} <> tail,_ =>
          do IO<List<&2,Controller.Page>>: return tail)

def get_views(pages: List<&2, Controller.Page>) -> List<&2,Json.Json>:
  match pages:
    case Nil{}: []
    case Controller.Page{_,_,_,_,items} <> tail:
      List.append(&2,Json.Json,Controller.views(items),get_views(tail))

def select_forms(items: List<&2,Action>, +dir: String, +views: List<&2,Json.Json>) -> IO(List<&2,Action>):
  match items:
    case Nil{}: do IO<List<&2,Action>>: return []
    case Action{id,+name,verb,route,+path,+candidate,+content,access,indexed} <> rest:
      do IO<List<&2,Action>>:
        live : Bool <- Lex.select(IO(Bool),candidate && Doc.exists(Doc.get(content,"text/html")),_ =>
          do IO<Bool>:
            dispatch : Json.Json <- Controller.action_dispatch(dir ++ "/" ++ path)
            return FormMode.enabled(name,dispatch,views),_ => do IO<Bool>: return candidate)
        tail : List<&2,Action> <- select_forms(rest,dir,views)
        return Action{id,name,verb,route,path,live,content,access,indexed} <> tail

def owners(pages: List<&2,Controller.Page>, +route: String) -> List<&2,String>:
  match pages:
    case Nil{}: []
    case Controller.Page{path,_,_,source,_} <> rest:
      +tail = owners(rest,route)
      Lex.select(List<&2,String>,Controller.contains_form(source,route),_ =>
        ("PageRouter.Owner{" ++ String.quote(Layouts.pattern(route)) ++ ", " ++ String.quote(Layouts.pattern(path)) ++ "}") <> tail,
        _ => tail)

def form_pages(items: List<&2,Action>, +pages: List<&2,Controller.Page>) -> List<&2,String>:
  match items:
    case Nil{}: []
    case Action{_,+name,_,+route,_,True{},content,_,_} <> rest:
      +tail = form_pages(rest,pages)
      Lex.select(List<&2,String>,Doc.exists(Doc.get(content,"text/html")) &&
        List.is_empty(&2,Controller.Page,Controller.injected(pages,name)) && List.is_empty(&2,Text.Field,Controller.page_views(pages,name,route)),_ =>
        List.append(&2,String,owners(pages,route),tail),_ => tail)
    case _ <> rest: form_pages(rest,pages)

def handler_cases(items: List<&2, Action>, +dir: String, +out: String, +views: List<&2,Controller.Page>) -> IO(Controller.Link):
  match items:
    case Nil{}:
      do IO<Controller.Link>:
        return Controller.Link{"","",""}
    case Action{_, +name, _, route, path, live, +content, _, indexed} <> rest:
      do IO<Controller.Link>:
        +item : Controller.Link <- Lex.select(IO(Controller.Link),live,_ => Controller.binding(dir ++ "/" ++ path,name,views,route,out,Doc.exists(Doc.get(content,"text/html")),Doc.exists(Doc.get(content,"application/json")),indexed),
          _ => do IO<Controller.Link>: return Controller.Link{"",Controller.action(views,"Action" ++ name),""})
        +tail : Controller.Link <- handler_cases(rest,dir,out,views)
        return Controller.Link{Controller.import_text(item) ++ Controller.import_text(tail),"    case Api.On" ++ name ++ "{}: " ++ Controller.expression(item) ++ "\n" ++ Controller.expression(tail),Controller.defaults(item) ++ Controller.defaults(tail)}

def live_form(item: Action) -> Bool:
  Action{_, _, _, _, _, live, _, _, _} = item
  live

def endpoints(items: List<&2, Action>, +cases: String, +localized: Bool, mcp: Bool) -> String:
  match items:
    case Nil{}: "def endpoints() -> List<&1, Router.Endpoint>:\n  []\n"
    case _:
      +handler = Text.choose(String,localized,"_with(~Messages.Locale,~handler,locale)","(~handler)")
      "def handler(" ++ Text.choose(String,localized,"+locale: Messages.Locale, ","") ++ "op: Api.Operation) -> Api.Handler(op):\n  match op:\n" ++
      cases ++ "\ndef endpoints(" ++ Text.choose(String,localized,"+locale: Messages.Locale","") ++ ") -> List<&1, Router.Endpoint>:\n  " ++
      Text.choose(String,mcp,"Api.mount_mcp" ++ Text.choose(String,localized,"_with(~Messages.Locale,~handler,locale,","(~handler,") ++ "Tools.tools()) <> ","") ++
      "Api.mount" ++ handler ++ "\n"

def describe(+doc: Json.Json) -> Result<&2, &2, String, List<&2, Action>>:
  +version = Doc.text(Doc.get(doc, "openapi"))
  do Result<&2, &2, String, List<&2, Action>>:
    +items : List<&2, Action> <- actions(Graph.object(Doc.get(doc, "paths")), doc,
      String.starts_with(version, "3.0."), String.starts_with(version, "3.2."))
    _ : Unit <- check_unique(items, [])
    return items

def source(+path: String, +module: Bool, result: Result<&2, &2, String, List<&2, Action>>) -> IO(String):
  match result:
    case Fail{error}: IO.die(String, 1, path ++ ": " ++ error)
    case Done{+items}:
      +dir = Host.parent(path)
      +contract = Paths.basename(path)
      do IO<String>:
        imports : String <- controller_imports(items, dir, Text.choose(String,module,"../","./"))
        +found : List<&2, String> <- walk_dir(dir ++ "/routes", "routes")
        check_orphans(verbs(found), expected_files(items), contract)
        special : List<&2, String> = List.filter(~String, ~(path => view_file(Paths.basename(path))), found)
        +routes : List<&2, Layouts.Target> <- targets(items,dir)
        +folders : List<&2, Layouts.Folder> <- Layouts.discover(Layouts.dirs(special, []), dir, routes, routes)
        +live : Bool = List.any(~&2,~Action,~live_form,items)
        +mcp : Bool <- Host.is_file(dir ++ "/mcp.bend")
        catalog : Bool <- Host.is_file(dir ++ "/messages.mf2.json")
        +views : List<&2,Controller.Page> <- Lex.select(IO(List<&2,Controller.Page>),live || catalog,_ => pages(items,dir),_ => do IO<List<&2,Controller.Page>>: return [])
        +selected : List<&2,Action> <- select_forms(items,dir,get_views(views))
        +linked : Controller.Link <- handler_cases(selected,dir,Text.choose(String,module,dir ++ "/Gen",dir),views)
        more : String = Controller.import_text(linked) ++ "\n" ++ Controller.defaults(linked)
        +cases : String = Controller.expression(linked)
        +localized : Bool = String.contains(cases,"(locale") || String.contains(cases,",locale,")
        +language : Bool = localized || Layouts.localized(folders)
        return "import Base\nimport bend-web-framework@0.1.2.0/Router.bend as Router\n" ++
          "import bend-web-framework@0.1.2.0/Form.bend as Form\n" ++
          "import ./" ++ Text.choose(String,module,"","Gen/") ++ "PageRouter.bend as PageRouter\nimport ./" ++ Text.choose(String,module,"","Gen/") ++ "Layout.bend as Layout\n" ++
          "import bend-web-framework@0.1.2.0/Controller.bend as Controller\nimport bend-web-framework@0.1.2.0/Http.bend as Http\nimport bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
          Text.choose(String,mcp,"import " ++ Text.choose(String,module,"../","./") ++ "mcp.bend as Tools\n","") ++
          Layouts.modules(folders,Text.choose(String,module,"../","./")) ++
          Text.choose(String,language,"import bend-web-framework@0.1.2.0/I18n.bend as I18n\nimport ./" ++ Text.choose(String,module,"","Gen/") ++ "Messages.bend as Messages\n","") ++
          "import " ++ Text.choose(String,module,"./Types.bend","./" ++ contract) ++ " as Api\n" ++ imports ++ more ++ "\n" ++ Layouts.source(folders,routes,language,endpoints(items,cases,localized,mcp),localized,mcp,form_pages(selected,views))
