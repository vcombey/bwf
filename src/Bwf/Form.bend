import Base
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http
import ../../libs/html/Html.bend as Html

type Error is Data:
  Error{field: String, message: String}

type FieldError<-A: Data> is Data:
  FieldError{field: String, message: String}

type Submission<-A: Data> is Data:
  Accepted{value: A}
  Rejected{fields: List<&2, Text.Field>, errors: List<&2, FieldError<A>>}

def check_field(~A: Data, ~V: Data, key: String, result: Result<&2, &2, String, V>) -> List<&2, FieldError<A>>:
  match result:
    case Done{_}: []
    case Fail{reason}: [FieldError{key, reason}]

def decoded_submission(~A: Data, result: Result<&2, &2, String, A>, +fields: List<&2, Text.Field>, inspect: List<&2, Text.Field> -> List<&2, FieldError<A>>) -> Submission<A>:
  match result:
    case Done{value}: Accepted{value}
    case Fail{reason}:
      +errors = inspect(fields)
      Rejected{fields, Text.choose(List<&2, FieldError<A>>, List.is_empty(&2,FieldError<A>,errors), [FieldError{"",reason}], errors)}

def submission(~A: Data, decode: List<&2, Text.Field> -> Result<&2, &2, String, A>,
               inspect: List<&2, Text.Field> -> List<&2, FieldError<A>>, +fields: List<&2, Text.Field>) -> Submission<A>:
  decoded_submission(~A, decode(fields), fields, inspect)

def submitted(fields: List<&2,Text.Field>, key: String) -> String:
  Text.value_or(Text.lookup(fields,key),"")

type State<-A: Data> is Data:
  State{value: A, errors: List<&2, FieldError<A>>}

def attach_failure(~A: Data, error: FieldError<A>, state: State<A>) -> State<A>:
  State{value, errors} = state
  State{value, error <> errors}

def when_invalid(~A: Data, valid: Bool, error: FieldError<A>) -> List<&2, FieldError<A>>:
  Text.choose(List<&2, FieldError<A>>, valid, [], [error])

type Feedback is Data:
  Feedback{name: String, id: String, message: String}

type Decoration is Data:
  Decoration{placed: Bool, nodes: List<&2, Html.Html>}

def was_placed(result: Decoration) -> Bool:
  Decoration{placed, _} = result
  placed

def decorated_nodes(result: Decoration) -> List<&2, Html.Html>:
  Decoration{_, nodes} = result
  nodes

def has(fields: List<&2, Text.Field>, name: String) -> Bool:
  Maybe.is_some(&2, String, Text.lookup(fields, name))

def without_fields(fields: List<&2, Text.Field>, +names: List<&2, String>) -> List<&2, Text.Field>:
  match fields:
    case Nil{}: []
    case Text.Field{+name, value} <> rest:
      +tail = without_fields(rest, names)
      Text.choose(List<&2, Text.Field>, List.contains(~String, ~String.eq, names, name), tail, Text.Field{name, value} <> tail)

def named_control(+tag: String, +attrs: List<&2, Text.Field>, name: String) -> Bool:
  List.contains(~String, ~String.eq, ["input", "textarea", "select"], String.to_lower(tag)) &&
    String.eq(Text.value_or(Text.lookup(attrs, "name"), ""), name) &&
    Bool.not(String.eq(Text.value_or(Text.lookup(attrs, "type"), ""), "hidden"))

def contains_control(nodes: List<&2, Html.Html>, +name: String) -> Bool:
  match nodes:
    case Nil{}: False{}
    case Html.Void{tag, attrs} <> rest: named_control(tag, attrs, name) || contains_control(rest, name)
    case Html.Element{tag, attrs, children} <> rest:
      named_control(tag, attrs, name) || contains_control(children, name) || contains_control(rest, name)
    case Html.Fragment{children} <> rest: contains_control(children, name) || contains_control(rest, name)
    case _ <> rest: contains_control(rest, name)

def contains_slot(nodes: List<&2, Html.Html>) -> Bool:
  match nodes:
    case Nil{}: False{}
    case Html.Element{_, attrs, children} <> rest: has(attrs, "data-bwf-field-error") || contains_slot(children) || contains_slot(rest)
    case Html.Fragment{children} <> rest: contains_slot(children) || contains_slot(rest)
    case _ <> rest: contains_slot(rest)

def invalid_attrs(+attrs: List<&2, Text.Field>, +id: String) -> List<&2, Text.Field>:
  +description = Text.value_or(Text.lookup(attrs, "aria-describedby"), "")
  +prior = Text.value_or(Text.lookup(attrs, "aria-invalid"), "")
  Text.Field{"aria-invalid", "true"} <> Text.Field{"aria-describedby", String.trim(description ++ " " ++ id)} <>
    Text.Field{"data-bwf-invalid", id} <> Text.Field{"data-bwf-original-invalid", prior} <>
    without_fields(attrs, ["aria-invalid", "aria-describedby", "data-bwf-invalid", "data-bwf-original-invalid"])

def message_attrs(attrs: List<&2, Text.Field>, name: String, id: String) -> List<&2, Text.Field>:
  Text.Field{"role", "alert"} <> Text.Field{"id", id} <> Text.Field{"data-bwf-error-for", name} <>
    without_fields(attrs, ["id", "role", "hidden", "data-bwf-error-for"])

def inline_error(message: String) -> Html.Html:
  Html.Text{message}

def emit_error(place: Bool, feedback: Feedback, tail: List<&2, Html.Html>) -> List<&2, Html.Html>:
  match place:
    case False{}: tail
    case True{}:
      Feedback{name, id, message} = feedback
      Html.Element{"span", message_attrs([], name, id), [Html.Text{message}]} <> tail

def decorate(nodes: List<&2, Html.Html>, +feedback: Feedback, +local: Bool, +placed: Bool) -> Decoration:
  match nodes:
    case Nil{}: Decoration{placed, []}
    case Html.Void{+tag, +attrs} <> rest:
      Feedback{name, id, _} = feedback
      +control = named_control(tag, attrs, name)
      +place = control && Bool.not(local || placed)
      +result = decorate(rest, feedback, local, placed || place)
      Decoration{was_placed(result), Html.Void{tag, Text.choose(List<&2, Text.Field>, control, invalid_attrs(attrs, id), attrs)} <>
        emit_error(place, feedback, decorated_nodes(result))}
    case Html.Element{+tag, +attrs, +children} <> rest:
      Feedback{+name, +id, message} = feedback
      +slot = local && Bool.not(placed || has(attrs, "data-bwf-error-for")) && has(attrs, "data-bwf-field-error")
      +control = named_control(tag, attrs, name)
      +label = String.eq(tag, "label") && contains_control(children, name)
      +place = (control || label) && Bool.not(local || placed)
      +group = has(attrs, "data-bwf-field") && contains_slot(children) && contains_control(children, name)
      +child = decorate(children, feedback, local || group || label, placed || place || slot)
      inner = decorated_nodes(child)
      updated = Text.choose(List<&2, Text.Field>, slot, message_attrs(attrs, name, id),
        Text.choose(List<&2, Text.Field>, control, invalid_attrs(attrs, id), attrs))
      content = Text.choose(List<&2, Html.Html>, slot, [Html.Text{message}], inner)
      +result = decorate(rest, feedback, local, was_placed(child))
      Decoration{was_placed(result), Html.Element{tag, updated, content} <> emit_error(place, feedback, decorated_nodes(result))}
    case Html.Fragment{children} <> rest:
      +child = decorate(children, feedback, local, placed)
      +result = decorate(rest, feedback, local, was_placed(child))
      Decoration{was_placed(result), Html.Fragment{decorated_nodes(child)} <> decorated_nodes(result)}
    case node <> rest:
      +result = decorate(rest, feedback, local, placed)
      Decoration{was_placed(result), node <> decorated_nodes(result)}

def feedback_nodes(~A: Data, errors: List<&2, FieldError<A>>, +form_id: String,
                   +nodes: List<&2, Html.Html>, +seen: List<&2, String>) -> List<&2, Html.Html>:
  match errors:
    case Nil{}: nodes
    case FieldError{"", message} <> rest:
      Html.Element{"p",[Text.Field{"role","alert"}],[Html.Text{message}]} <> feedback_nodes(~A,rest,form_id,nodes,seen)
    case FieldError{+name, message} <> rest:
      result = Text.choose(Decoration, List.contains(~String, ~String.eq, seen, name), Decoration{False{}, nodes},
        decorate(nodes, Feedback{name, "bwf-error-" ++ Text.encode(form_id) ++ "-" ++ Text.encode(name), message}, False{}, False{}))
      feedback_nodes(~A, rest, form_id, decorated_nodes(result), name <> seen)

# Decorate a rendered form. The controller supplies errors and the view owns its markup.
def feedback(~A: Data, errors: List<&2, FieldError<A>>, view: Html.Html) -> Html.Html:
  match errors view:
    case first <> rest Html.Element{"form", +attrs, children}:
      +key = Text.value_or(Text.lookup(attrs, "id"), Text.value_or(Text.lookup(attrs, "action"), ""))
      Html.Element{"form", Text.Field{"data-bwf-invalid-form", "true"} <> attrs, feedback_nodes(~A, first <> rest, key, children, [])}
    case _ html: html

def render(~A: Data, state: State<A>, view: A -> Html.Html) -> Html.Html:
  State{value, errors} = state
  feedback(~A, errors, view(value))

def style_message(~render_message: String -> Html.Html, styled: Bool, message: String) -> Html.Html:
  match styled:
    case True{}: render_message(message)
    case False{}: Html.Text{message}

def style_errors(~render_message: String -> Html.Html, nodes: List<&2, Html.Html>) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Element{"span", +attrs, Html.Text{message} <> Nil{}} <> rest:
      style = has(attrs, "data-bwf-error-for") && Bool.not(has(attrs, "data-bwf-field-error"))
      Html.Element{"span", attrs, [style_message(~render_message, style, message)]} <>
        style_errors(~render_message, rest)
    case Html.Element{tag, attrs, children} <> rest:
      Html.Element{tag, attrs, style_errors(~render_message, children)} <> style_errors(~render_message, rest)
    case Html.Fragment{children} <> rest:
      Html.Fragment{style_errors(~render_message, children)} <> style_errors(~render_message, rest)
    case node <> rest: node <> style_errors(~render_message, rest)

def nonempty(name: String, +value: String) -> Result<&2, &2, Error, String>:
  Text.choose(Result<&2, &2, Error, String>, String.is_empty(String.trim(value)), Fail{Error{name, "Required"}}, Done{value})

def required(fields: List<&2, Text.Field>, +name: String) -> Result<&2, &2, Error, String>:
  nonempty(name, Text.value_or(Text.lookup(fields, name), ""))

def max_length(name: String, +value: String, max: Nat) -> Result<&2, &2, Error, String>:
  Text.choose(Result<&2, &2, Error, String>, Nat.is_le(String.length(value), max), Done{value}, Fail{Error{name, "Too long"}})

def unsigned_result(name: String, value: Maybe<&2, U32>) -> Result<&2, &2, Error, U32>:
  match value:
    case None{}: Fail{Error{name, "Expected unsigned integer"}}
    case Some{x}: Done{x}

def unsigned(name: String, value: String) -> Result<&2, &2, Error, U32>:
  unsigned_result(name, U32.read(value))

def parse(+request: Http.Request) -> Result<&2, &2, String, List<&2, Text.Field>>:
  header = Text.value_or(Http.header(request,"content-type"),"")
  media = Text.value_or(List.head(&2,String,String.split(header,';')),"")
  Text.choose(Result<&2, &2, String, List<&2, Text.Field>>, String.eq(String.to_lower(String.trim(media)), "application/x-www-form-urlencoded"),
    Text.form(Http.request_body(request)), Fail{"Expected form content type"})
