import Base
import ../../libs/html/Html.bend as Html
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Text.bend as Text
import ./Action.bend as Action
import ./Controller.bend as Controller
import ./ErrorPage.bend as ErrorPage

type Layer is Type:
  Layer{key: String, render: Maybe<&1, Html.Html -> Action.Task<ErrorPage.Error, Html.Html>>, not_found: Maybe<&1, Unit -> Html.Html>, error: Maybe<&1, Unit -> Html.Html>}

def pure(body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  Action.Task.pure(ErrorPage.Error, Html.Html, body)

def lift(io: IO(Html.Html)) -> Action.Task<ErrorPage.Error, Html.Html>:
  Action.Task{do IO<Result<&1, &1, ErrorPage.Error, Html.Html>>:
    body : Html.Html <- io
    return Done{body}}

type Content is Data:
  Pending{head: List<&2, Html.Html>, body: Html.Html}
  Complete{document: Html.Html}
  Searching{error: ErrorPage.Error}
  Negotiated{error: ErrorPage.Error}

type State is Data:
  State{status: U32, fields: List<&2, Text.Field>, csrf: Maybe<&2, String>, current: Content}

# A layout may place its children next to a header without wrapping them.
def attributes(+fields: List<&2, Text.Field>, marker: Text.Field) -> List<&2, Text.Field>:
  Text.choose(List<&2, Text.Field>, Maybe.is_some(&2, String, Text.lookup(fields, "data-bwf-page")) ||
    Maybe.is_some(&2, String, Text.lookup(fields, "data-bwf-layout")), fields, marker <> fields)

def mark(nodes: List<&2, Html.Html>, +marker: Text.Field) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Element{tag, fields, children} <> rest:
      Html.Element{tag, attributes(fields, marker), children} <> mark(rest, marker)
    case Html.Void{tag, fields} <> rest: Html.Void{tag, attributes(fields, marker)} <> mark(rest, marker)
    case node <> rest: node <> mark(rest, marker)

def pending(parts: List<&2, Html.Html> & List<&2, Html.Html>, marker: Text.Field, head: List<&2, Html.Html>) -> Content:
  (local, body) = parts
  Pending{List.append(&2, Html.Html, local, head), Html.Fragment{mark(body, marker)}}

def field(key: Maybe<&2, String>) -> Text.Field:
  match key:
    case None{}: Text.Field{"data-bwf-page", ""}
    case Some{id}: Text.Field{"data-bwf-layout", id}

def root(key: String, nodes: List<&2, Html.Html>, head: List<&2, Html.Html>) -> Html.Html:
  Html.Fragment{Html.merge_document_head(head, mark(Html.document_nodes(nodes), Text.Field{"data-bwf-root", key}))}

def content(standalone: Bool, nodes: List<&2, Html.Html>, key: Maybe<&2, String>, head: List<&2, Html.Html>) -> Content:
  match standalone key:
    case True{} None{}: Complete{Html.Fragment{nodes}}
    case True{} Some{id}:
      Complete{root(id, nodes, head)}
    case False{} marker: pending(Html.split_head(nodes, [], []), field(marker), head)

def split(view: Html.Html, key: Maybe<&2, String>, head: List<&2, Html.Html>) -> Content:
  +nodes = Html.flatten([view])
  content(Html.document_root(Html.document_nodes(nodes)), nodes, key, head)

def error_page(choice: Maybe<&2, Accept.Representation>, +error: ErrorPage.Error, fields: List<&2, Text.Field>, csrf: Maybe<&2, String>) -> State:
  match choice:
    case Some{Accept.Html{}}:
      State{ErrorPage.status(error), Controller.response_header(Text.Field{"Vary", "Accept"}, fields), csrf, Searching{error}}
    case _: State{ErrorPage.status(error), fields, csrf, Negotiated{error}}

def view_at(current: Content, missing: Maybe<&1, Unit -> Html.Html>, failed: Maybe<&1, Unit -> Html.Html>) -> Content:
  match current missing failed:
    case Searching{ErrorPage.NotFound{}} Some{view} _: split(view(Unit{}), None{}, [])
    case Searching{ErrorPage.Internal{}} _ Some{view}: split(view(Unit{}), None{}, [])
    case other _ _: other

def rendered(result: Result<&1, &1, ErrorPage.Error, Html.Html>, key: String, head: List<&2, Html.Html>,
             status: U32, fields: List<&2, Text.Field>, csrf: Maybe<&2, String>, preference: Maybe<&2, Accept.Representation>) -> State:
  match result:
    case Done{view}: State{status, fields, csrf, split(view, Some{key}, head)}
    case Fail{error}: error_page(preference, error, fields, csrf)

def wrap(current: Content, render: Maybe<&1, Html.Html -> Action.Task<ErrorPage.Error, Html.Html>>, key: String,
         status: U32, fields: List<&2, Text.Field>, csrf: Maybe<&2, String>, preference: Maybe<&2, Accept.Representation>) -> IO(State):
  match current render:
    case Pending{head, body} Some{run}:
      do IO<State>:
        result : Result<&1, &1, ErrorPage.Error, Html.Html> <- Action.execute(ErrorPage.Error, Html.Html, run(body))
        return rendered(result, key, head, status, fields, csrf, preference)
    case other _:
      do IO<State>:
        return State{status, fields, csrf, other}

def step(state: State, layer: Layer, preference: Maybe<&2, Accept.Representation>) -> IO(State):
  State{status, fields, csrf, current} = state
  Layer{key, render, missing, failed} = layer
  wrap(view_at(current, missing, failed), render, key, status, fields, csrf, preference)

def finish(state: State) -> Controller.Response:
  match state:
    case State{status, fields, csrf, Complete{view}}: Controller.WithStatus{status, Controller.Page{view, fields, csrf}}
    case State{status, fields, csrf, Pending{head, body}}:
      view = root("bwf:default", Html.flatten([Html.page("", [body])]), head)
      Controller.WithStatus{status, Controller.Page{view, fields, csrf}}
    case State{status, fields, csrf, Searching{error}}:
      Controller.WithStatus{status, Controller.Page{ErrorPage.view(ErrorPage.defaults(), error), fields, csrf}}
    case State{_, fields, csrf, Negotiated{error}}: Controller.FrameworkError{error, fields, csrf}

# Each step consumes a layer even when its task fails. Only parents can handle that failure.
def compose(layers: List<&1, Layer>, +preference: Maybe<&2, Accept.Representation>, state: State) -> IO(Controller.Response):
  match layers:
    case Nil{}:
      do IO<Controller.Response>:
        return finish(state)
    case layer <> rest:
      do IO<Controller.Response>:
        next : State <- step(state, layer, preference)
        compose(rest, preference, next)

def apply_preferred(layers: List<&1, Layer>, +preference: Maybe<&2, Accept.Representation>, response: Controller.Response) -> IO(Controller.Response):
  match response:
    # A generated action explicitly requested its contracted HTML error view.
    case Controller.WithStatus{status, Controller.FrameworkError{error, fields, csrf}}:
      compose(layers, preference, State{status, fields, csrf, Searching{error}})
    case Controller.WithStatus{status, Controller.Page{view, fields, csrf}}:
      compose(layers, preference, State{status, fields, csrf, split(view, None{}, [])})
    case Controller.Page{view, fields, csrf}: compose(layers, preference, State{200, fields, csrf, split(view, None{}, [])})
    case Controller.FrameworkError{error, fields, csrf}: compose(layers, preference, error_page(preference, error, fields, csrf))
    case other:
      do IO<Controller.Response>:
        return other

# A missing HTML/JSON preference is valid for fixed responses. Keep it
# available for framework errors without imposing a 406 on those routes.
def apply(layers: List<&1, Layer>, headers: List<&2, Text.Field>, response: Controller.Response) -> IO(Controller.Response):
  apply_preferred(layers, Accept.preferred(headers), response)
