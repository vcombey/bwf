import Base
import ../OpenApiCode/Access.bend as Access
import ./Controller.bend as Controller
import ../OpenApiCode/Routes.bend as Routes
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Names.bend as Names
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Target is Data:
  Target{operation: String, method: String, pattern: String, file: String, access: Maybe<&2, Access.Mode>}

type View is Data:
  Absent{}
  View{file: String, alias: String, name: String, args: List<&2, Text.Field>, output: String}

type Folder is Data:
  Folder{path: String, pattern: String, operation: String, layout: View, missing: View, error: View}

def pattern(path: String) -> String:
  "/" ++ String.join(Routes.captures_for(Routes.path_segments(path)), "/")

def definition(fn: Maybe<&2, D.Function>, source: String, +file: String, alias: String, +name: String) -> IO(View):
  match fn:
    case None{}: IO.die(View, 1, file ++ ": expected def " ++ name)
    case Some{D.Function{_, +end, _, _, args}}:
      arrow = D.skip(Lex.Cursor{String.drop(source, end), end})
      +start = D.skip(Lex.advance(arrow, 2n))
      output = String.take(Lex.text(start), Nat.sub(Lex.at(D.word(start)), Lex.at(start)))
      do IO<View>:
        return View{file, alias, name, args, output}

def read(+dir: String, +path: String, +name: String) -> IO(View):
  +file = path ++ "/" ++ name ++ ".bend"
  +full = dir ++ "/" ++ file
  do IO<View>:
    exists : Bool <- Host.is_file(full)
    Lex.select(IO(View), exists, _ =>
      do IO<View>:
        +source : String <- Host.read(full)
        definition(Controller.lookup(Controller.declarations(source), name), source, file, "View_" ++ Names.escape_name(file), name),
      _ => do IO<View>: return Absent{})

def imports(view: View, prefix: String) -> String:
  match view:
    case Absent{}: ""
    case View{file, alias, _, _, _}: "import " ++ prefix ++ file ++ " as " ++ alias ++ "\n"

def modules(xs: List<&2, Folder>, +prefix: String) -> String:
  match xs:
    case Nil{}: ""
    case Folder{_, _, _, a, b, c} <> rest:
      imports(a, prefix) ++ imports(b, prefix) ++ imports(c, prefix) ++ modules(rest, prefix)

def needs(args: List<&2, Text.Field>, +suffix: String) -> Bool:
  match args:
    case Nil{}: False{}
    case Text.Field{_, kind} <> rest: String.ends_with(kind, suffix) || needs(rest, suffix)

def uses(view: View, suffix: String) -> Bool:
  match view:
    case Absent{}: False{}
    case View{_, _, _, args, _}: needs(args, suffix)

def localized(xs: List<&2, Folder>) -> Bool:
  match xs:
    case Nil{}: False{}
    case Folder{_, _, _, a, b, c} <> rest:
      uses(a, ".Locale") || uses(b, ".Locale") || uses(c, ".Locale") || localized(rest)

def validate(+folder: Folder, targets: List<&2, Target>) -> IO(Unit):
  Folder{+path, _, _, +layout, _, _} = folder
  match targets:
    case Nil{}: do IO<Unit>: return Unit{}
    case Target{_, _, _, _, None{}} <> rest: validate(folder, rest)
    case Target{_, _, _, +file, Some{+access}} <> rest:
      restricted = uses(layout, ".SignedIn") && Bool.not(Access.signed(access))
      session = uses(layout, ".Context") && Bool.not(Access.session(access))
      Lex.select(IO(Unit), String.starts_with(file, path ++ "/") && (restricted || session),
        _ => IO.die(Unit, 1, file ++ " (" ++ Access.context(access) ++ ") cannot supply the session required by " ++ path ++ "/layout.bend"),
        _ => validate(folder, rest))

def include(folder: Folder, tail: List<&2, Folder>) -> List<&2, Folder>:
  match folder:
    case Folder{_, _, _, Absent{}, Absent{}, Absent{}}: tail
    case other: other <> tail

def first_page(items: List<&2, Target>, +path: String, +fallback: String) -> String:
  match items:
    case Nil{}: fallback
    case Target{op, _, _, file, Some{_}} <> more:
      Lex.select(String, String.starts_with(file, path ++ "/"), _ => op, _ => first_page(more, path, fallback))
    case _ <> more: first_page(more, path, fallback)

def discover(+dirs: List<&2, String>, +dir: String, +targets: List<&2, Target>, pending: List<&2, Target>) -> IO(List<&2, Folder>):
  match dirs pending:
    case Nil{} _: do IO<List<&2, Folder>>: return []
    case +path <> rest Target{op, _, route, file, _} <> more:
      Lex.select(IO(List<&2, Folder>), String.starts_with(file, path ++ "/"), _ =>
        do IO<List<&2, Folder>>:
          layout : View <- read(dir, path, "layout")
          missing : View <- read(dir, path, "not_found")
          failed : View <- read(dir, path, "error")
          depth : Nat = List.length(&2, String, String.split(path, '/'))
          prefix : String = String.join(List.take(&2, String, String.split(route, '/'), depth), "/")
          +folder : Folder = Folder{path, prefix, first_page(targets, path, op), layout, missing, failed}
          validate(folder, targets)
          tail : List<&2, Folder> <- discover(rest, dir, targets, targets)
          return include(folder, tail),
        _ => discover(dirs, dir, targets, more))
    case +path <> rest Nil{}: IO.die(List<&2, Folder>, 1, path ++ ": no matching OpenAPI route")

def dirs(files: List<&2, String>, +seen: List<&2, String>) -> List<&2, String>:
  match files:
    case Nil{}: List.sort(~String, ~String.is_le, seen)
    case file <> rest:
      +path = Host.parent(file)
      dirs(rest, Text.choose(List<&2, String>, List.contains(~String, ~String.eq, seen, path), seen, path <> seen))

def arg(+name: String, +kind: String) -> String:
  Lex.select(String, String.ends_with(kind, ".Html"), _ => "body", _ =>
    Lex.select(String, String.ends_with(kind, ".Locale"), _ => "locale", _ =>
      Lex.select(String, String.ends_with(kind, ".Context") || String.ends_with(kind, ".SignedIn"), _ => "context", _ => "capture_" ++ name)))

def args(fields: List<&2, Text.Field>) -> List<&2, String>:
  match fields:
    case Nil{}: []
    case Text.Field{name, kind} <> rest: arg(name, kind) <> args(rest)

def render(+output: String, +call: String) -> String:
  Lex.select(String, String.eq(output, "IO"), _ => "Layout.lift(" ++ call ++ ")", _ =>
    Text.choose(String, String.ends_with(output, ".Task"), call, "Layout.pure(" ++ call ++ ")"))

def call(view: View) -> String:
  match view:
    case Absent{}: "None{}"
    case View{_, alias, +name, params, output}:
      +expr = alias ++ "." ++ name ++ "(" ++ String.join(args(params), ", ") ++ ")"
      "Some{" ++ Text.choose(String, String.eq(name, "layout"), "body => " ++ render(output, expr), "_ => " ++ expr) ++ "}"

def requested(view: View) -> List<&2, String>:
  match view:
    case Absent{}: []
    case View{_, _, _, fields, _}: args(fields)

def parameters(parts: List<&2, String>, +used: List<&2, String>) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case SCon{':', +name} <> rest:
      +tail = parameters(rest, used)
      Text.choose(List<&2, String>, List.contains(~String, ~String.eq, used, "capture_" ++ Names.identifier(name)), name <> tail, tail)
    case _ <> rest: parameters(rest, used)

def capture(names: List<&2, String>, +op: String, inner: String) -> String:
  match names:
    case Nil{}: inner
    case +name <> rest:
      "Api.capture_" ++ op ++ "_" ++ Names.escape_name(name) ++ "(Layout.Layer, fields, +capture_" ++ Names.identifier(name) ++ " => " ++ capture(rest, op, inner) ++ ")"

# Only decode requested parameters. Bend checks every HTML operation that
# can reach the same view, including operations with different path codecs.
def readers(targets: List<&2, Target>, +path: String, +names: List<&2, String>, +inner: String, +fallback: String) -> String:
  match targets:
    case Nil{}: capture(names, fallback, inner)
    case Target{+op, method, route, +file, Some{_}} <> rest:
      +tail = readers(rest, path, names, inner, fallback)
      Lex.select(String, String.starts_with(file, path ++ "/") && Bool.not(String.eq(op, fallback)), _ =>
        "PageRouter.choose(selected, " ++ String.quote(method ++ " " ++ route) ++ ", _ => " ++ capture(names, op, inner) ++ ", _ => " ++ tail ++ ")",
        _ => tail)
    case _ <> rest: readers(rest, path, names, inner, fallback)

def scope(folder: Folder, targets: List<&2, Target>) -> String:
  Folder{path, +route, op, +layout, +missing, +failed} = folder
  used = List.append(&2, String, requested(layout), List.append(&2, String, requested(missing), requested(failed)))
  +names = parameters(String.split(route, '/'), used)
  +item = "Some{Layout.Layer{key, " ++ call(layout) ++ ", " ++ call(missing) ++ ", " ++ call(failed) ++ "}}"
  +ctx = Lex.select(String, uses(layout, ".SignedIn"), _ => "PageRouter.with_user(PageRouter.signed_in(reader), context => " ++ item ++ ")", _ =>
    Text.choose(String, uses(layout, ".Context"), "PageRouter.with_context(reader, context => " ++ item ++ ")", item))
  expr = Lex.select(String, List.is_empty(&2, String, names), _ => ctx, _ => readers(targets, path, names, ctx, op))
  "PageRouter.Scope{" ++ String.quote(route) ++ ", +key => +fields => " ++ expr ++ "}"

def recovery(failed: View, remaining: List<&2, String>) -> List<&2, String>:
  match failed:
    case Absent{}: remaining
    case view: scope(Folder{"routes", "", "", Absent{}, Absent{}, view}, []) <> remaining

def scopes(xs: List<&2, Folder>, +targets: List<&2, Target>) -> List<&2, String>:
  match xs:
    case Nil{}: []
    # A root task can fail after the page has been selected. Keep the pure
    # root error view available outside that task, without running it twice.
    case Folder{"routes", +path, +op, +layout, missing, +failed} <> rest:
      item = scope(Folder{"routes", path, op, layout, missing, failed}, [])
      recovery(failed, item <> scopes(rest, targets))
    case item <> rest: scope(item, targets) <> scopes(rest, targets)

def patterns(xs: List<&2, Target>) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case Target{_, _, path, _, _} <> rest: String.quote(path) <> patterns(rest)

def source(folders: List<&2, Folder>, +targets: List<&2, Target>, +locale: Bool, +endpoints: String, +actions_locale: Bool, mcp: Bool, +owners: List<&2, String>) -> String:
  +param = Text.choose(String, locale, "+locale: Messages.Locale, ", "")
  +args = Text.choose(String, locale, "locale, ", "")
  +lang = Text.choose(String, locale, "Messages.Locale", "Unit")
  +input = Text.choose(String, locale, "locale", "Unit{}")
  +request : String = "config: Controller.Config, request: Http.Request) -> IO(Http.Response):\n"
  +handler = Text.choose(String, actions_locale, "~handler", "~(+_ => handler)")
  +mount = "~" ++ lang ++ ", " ++ handler
  +extra = Text.choose(String, mcp, "Api.mount_mcp_with(" ++ mount ++ ", " ++ input ++ ", Tools.tools()) <> ", "")
  +plain = "Api.mount_pages_with(" ++ mount ++ ", ~render_page, " ++ input ++ ")"
  +forms = Bool.not(List.is_empty(&2, String, owners))
  +mounted = Text.choose(String, forms, "Api.mount_pages_with(~FormApp, ~form_handler, ~form_page, FormApp{" ++ input ++ ", config})", plain)
  handlers = Text.choose(String, List.is_empty(&2, Target, targets), "[]", extra ++ mounted)
  +redisplay = Text.choose(String, forms,
    "\ntype FormApp is Data:\n  FormApp{language: " ++ lang ++ ", config: Controller.Config}\n\ndef form_handler(+app: FormApp, op: Api.Operation) -> Api.Handler(op):\n  FormApp{locale, _} = app\n  handler(" ++ Text.choose(String, actions_locale, "locale, ", "") ++ "op)\n" ++
    "\ndef form_page(+app: FormApp, pattern: String, reader: Maybe<&2, Controller.Context>, request: Http.Request, action: IO(Controller.Response)) -> IO(Controller.Response):\n" ++
    "  FormApp{+locale, config} = app\n  +pattern = pattern\n  +request = request\n  PageRouter.form_page([" ++ String.join(owners, ", ") ++ "], pattern, request, action,\n" ++
    "    render_page(locale, pattern, reader, request), config, _ => " ++ plain ++ ")\n", "")
  "\ndef scopes(" ++ param ++ "+selected: String, +reader: Maybe<&2, Controller.Context>) -> List<&1, PageRouter.Scope>:\n  [" ++
    String.join(scopes(folders, targets), ",\n   ") ++ "]\n" ++
    "\ndef render_page(+locale: " ++ lang ++ ", pattern: String, reader: Maybe<&2, Controller.Context>, request: Http.Request, action: IO(Controller.Response)) -> IO(Controller.Response):\n" ++
    "  +pattern = pattern\n  +request = request\n  PageRouter.wrap(scopes(" ++ args ++ "Http.request_method(request) ++ \" \" ++ pattern, reader), pattern, request, action)\n" ++
    Lex.select(String,String.contains(endpoints,"form_layout("),_ =>
      "\ndef form_layout(wire: Http.Request, pattern: String, reader: Maybe<&2, Controller.Context>, request: Http.Request, action: IO(Controller.Response)) -> IO(Controller.Response):\n  render_page(" ++
        Text.choose(String,locale,"I18n.for_request(~Messages.Locale, ~Messages.locale_from_code, Messages.default_locale(), wire)","Unit{}") ++ ",pattern,reader,request,action)\n",_ => "") ++
    "\n" ++ endpoints ++ redisplay ++
    "\ndef dispatch_with_form_theme(~theme: String -> Html.Html, " ++ param ++ request ++
    "  +config = config\n  PageRouter.dispatch(~theme, " ++ handlers ++ ", [" ++ String.join(patterns(targets), ", ") ++ "],\n    scopes(" ++ args ++ "\"\", None{}), config, request)\n" ++
    "\ndef dispatch(" ++ param ++ request ++ "  dispatch_with_form_theme(~Form.inline_error, " ++ args ++ "config, request)\n" ++
    Text.choose(String, locale,
      "\ndef dispatch_localized(~theme: String -> Html.Html, config: Controller.Config, +request: Http.Request) -> IO(Http.Response):\n" ++
      "  locale = I18n.for_request(~Messages.Locale, ~Messages.locale_from_code, Messages.default_locale(), request)\n" ++
      "  do IO<Http.Response>:\n    response : Http.Response <- dispatch_with_form_theme(~theme, locale, config, request)\n" ++
      "    return PageRouter.vary_language(response)\n", "")
