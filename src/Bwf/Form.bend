import Base
import ../../libs/json/Json.bend as Json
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
  Html.BwfTextNode{message}

def emit_error(place: Bool, feedback: Feedback, tail: List<&2, Html.Html>) -> List<&2, Html.Html>:
  match place:
    case False{}: tail
    case True{}:
      Feedback{name, id, message} = feedback
      Html.Element{"span", message_attrs([], name, id), [Html.BwfTextNode{message}]} <> tail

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
      +invalid = group && String.eq(tag,"ui-field") && Bool.not(placed)
      +slot_attrs = Text.choose(List<&2,Text.Field>,String.eq(tag,"ui-field-error"),
        Text.Field{"match","true"} <> without_fields(attrs,["match"]),attrs)
      updated = Text.choose(List<&2, Text.Field>, slot, message_attrs(slot_attrs, name, id),
        Text.choose(List<&2, Text.Field>, control, invalid_attrs(attrs, id),
          Text.choose(List<&2, Text.Field>,invalid,Text.Field{"invalid",""} <> without_fields(attrs,["invalid"]),attrs)))
      content = Text.choose(List<&2, Html.Html>, slot, [Html.BwfTextNode{message}], inner)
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
      Html.Element{"p",[Text.Field{"role","alert"}],[Html.BwfTextNode{message}]} <> feedback_nodes(~A,rest,form_id,nodes,seen)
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
    case False{}: Html.BwfTextNode{message}

def style_errors(~render_message: String -> Html.Html, nodes: List<&2, Html.Html>) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Element{"span", +attrs, Html.BwfTextNode{message} <> Nil{}} <> rest:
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

# A selection is resolved before any field is decoded. Only an absent header submits.
type Scope is Data:
  Submit{}
  Preview{names: List<&2, String>}

def selected(scope: Scope, name: String) -> Bool:
  match scope:
    case Submit{}: True{}
    case Preview{names}: List.contains(~String, ~String.eq, names, name)

def selection(parts: List<&2, String>, +allowed: List<&2, String>, +seen: List<&2, String>) -> Result<&2, &2, String, Scope>:
  match parts:
    case Nil{}: Done{Preview{List.reverse(&2,String,seen)}}
    case part <> rest:
      +name = String.trim(part)
      valid = List.contains(~String,~String.eq,allowed,name) && Bool.not(List.contains(~String,~String.eq,seen,name))
      Text.choose(Result<&2,&2,String,Scope>,valid,selection(rest,allowed,name <> seen),Fail{"Invalid BWF-Validate selection"})

def raw(fields: List<&2, Text.Field>, +key: String) -> List<&2, String>:
  match fields:
    case Nil{}: []
    case Text.Field{name, value} <> rest:
      +tail = raw(rest, key)
      Text.choose(List<&2,String>,String.eq(name,key),value <> tail,tail)

def scope_values(values: List<&2,String>, +allowed: List<&2,String>) -> Result<&2,&2,String,Scope>:
  match values:
    case Nil{}: Done{Submit{}}
    case value <> Nil{}:
      +s = String.trim(value)
      Text.choose(Result<&2,&2,String,Scope>,String.eq(s,"*"),Done{Preview{allowed}},selection(String.split(s, ','), allowed, []))
    case _: Fail{"Repeated BWF-Validate header"}

def scope(headers: List<&2, Text.Field>, +allowed: List<&2, String>) -> Result<&2, &2, String, Scope>:
  scope_values(raw(headers, "bwf-validate"),allowed)

# A field owns its constraint type. The business error family is indexed by field.
type Problem<-X: Data> is Data:
  Missing{}
  Duplicate{}
  Malformed{}
  Constraint{reason: X}

type Checked<-A: Data, -X: Data> is Data:
  Unchecked{}
  Invalid{reason: Problem<X>}
  Valid{value: A}

type Issue<-F: Data, -E: F -> Data> is Data:
  Business{field: F, error: E(field)}

type Step<-F: Data, -E: F -> Data, -A: Data> is Data:
  Step{value: Maybe<&2,A>, errors: List<&2,Issue<F,E>>}

def outcome(~F: Data, ~E: F -> Data, ~A: Data, field: F, result: Result<&2,&2,E(field),A>) -> Step<F,E,A>:
  match result:
    case Fail{error}: Step{None{},[Business{field,error}]}
    case Done{value}: Step{Some{value},[]}

def transform(~F: Data, ~E: F -> Data, ~A: Data, ~X: Data, ~B: Data, +field: F, state: Checked<A,X>,
              rule: A -> IO(Result<&2,&2,E(field),B>)) -> IO(Step<F,E,B>):
  match state:
    case Valid{value}:
      do IO<Step<F,E,B>>:
        result : Result<&2,&2,E(field),B> <- rule(value)
        return outcome(~F,~E,~B,field,result)
    case _:
      do IO<Step<F,E,B>>:
        return Step{None{},[]}

def transform2(~F: Data, ~E: F -> Data, ~A: Data, ~X: Data, ~B: Data, ~Y: Data, ~C: Data, +field: F,
               left: Checked<A,X>, right: Checked<B,Y>, rule: A -> B -> IO(Result<&2,&2,E(field),C>)) -> IO(Step<F,E,C>):
  match left right:
    case Valid{x} Valid{y}:
      do IO<Step<F,E,C>>:
        result : Result<&2,&2,E(field),C> <- rule(x,y)
        return outcome(~F,~E,~C,field,result)
    case _ _:
      do IO<Step<F,E,C>>:
        return Step{None{},[]}

def keep(~A: Data, ~E: Data, value: A) -> IO(Result<&2,&2,E,A>):
  do IO<Result<&2,&2,E,A>>:
    return Done{value}

type Reason<-X: Data, -E: Data> is Data:
  Broken{reason: Problem<X>}
  Denied{error: E}

type Status<-X: Data, -E: Data> is Data:
  Unseen{}
  Passed{}
  Failed{reason: Reason<X,E>}

type Field<-X: Data, -E: Data> is Data:
  Field{raw: List<&2,String>, status: Status<X,E>}

type Secret<-X: Data, -E: Data> is Data:
  Secret{status: Status<X,E>}

def value(~X: Data, ~E: Data, field: Field<X,E>) -> String:
  Field{values,_} = field
  Text.value_or(List.head(&2,String,values),"")

def status(~X: Data, ~E: Data, field: Field<X,E>) -> Status<X,E>:
  Field{_,state} = field
  state

def state_of(~A: Data, ~X: Data, ~E: Data, input: Checked<A,X>, error: Maybe<&2,E>) -> Status<X,E>:
  match input error:
    case Unchecked{} _: Unseen{}
    case Invalid{reason} _: Failed{Broken{reason}}
    case Valid{_} Some{e}: Failed{Denied{e}}
    case Valid{_} None{}: Passed{}

def summarize(~X: Data, ~E: Data, ~P: Data, ~build: Reason<X,E> -> P, name: String, status: Status<X,E>) -> List<&2,Sigma<&2,&2,String,_ => P>>:
  match status:
    case Failed{reason}: [(name,build(reason))]
    case _: []

def refined_result(~A: Data, ~X: Data, result: Result<&2,&2,X,A>) -> Checked<A,X>:
  match result:
    case Fail{error}: Invalid{Constraint{error}}
    case Done{value}: Valid{value}

def refined(~A: Data, ~X: Data, enabled: Bool, values: List<&2,String>,
            decode: String -> Result<&2,&2,X,A>) -> Checked<A,X>:
  match enabled values:
    case False{} _: Unchecked{}
    case True{} Nil{}: Invalid{Missing{}}
    case True{} value <> Nil{}: refined_result(~A,~X,decode(value))
    case True{} _: Invalid{Duplicate{}}

def optional_result(~A: Data, ~X: Data, state: Checked<A,X>) -> Checked<Maybe<&2,A>,X>:
  match state:
    case Unchecked{}: Unchecked{}
    case Invalid{Missing{}}: Valid{None{}}
    case Invalid{problem}: Invalid{problem}
    case Valid{value}: Valid{Some{value}}

def wire_problem(values: List<&2,String>, repeated: Bool) -> Problem<Unit>:
  match values:
    case Nil{}: Missing{}
    case _ <> Nil{}: Malformed{}
    case _: Text.choose(Problem<Unit>,repeated,Malformed{},Duplicate{})

def examined(~A: Data, result: Result<&2,&2,String,A>, values: List<&2,String>, repeated: Bool) -> Checked<A,Unit>:
  match result:
    case Done{value}: Valid{value}
    case Fail{_}: Invalid{wire_problem(values,repeated)}

def examine(~A: Data, +fields: List<&2, Text.Field>, +name: String, repeated: Bool,
            decode: List<&2, Text.Field> -> Result<&2,&2,String,A>, +scope: Scope) -> Checked<A,Unit>:
  Text.choose(Checked<A,Unit>,selected(scope,name),examined(~A,decode(fields),raw(fields,name),repeated),Unchecked{})

def step_errors(-F: Data, -E: F -> Data, -A: Data, step: Step<F,E,A>) -> List<&2,Issue<F,E>>:
  Step{_,errors} = step
  errors

def checked_value(~F: Data, ~E: F -> Data, ~A: Data, ~X: Data, step: Step<F,E,A>) -> Checked<A,X>:
  match step:
    case Step{Some{value},_}: Valid{value}
    case _: Unchecked{}

def success(~F: Data, ~E: F -> Data, ~R: Data, effect: IO(R)) -> IO(Result<&2,&2,Issue<F,E>,R>):
  do IO<Result<&2,&2,Issue<F,E>,R>>:
    response : R <- effect
    return Done{response}

type Prepared<-I: Data, -V: Data> is Data:
  Prepared{input: I, values: V}

type Output is Data:
  Markup{html: Html.Html}
  ValidationJson{errors: List<&2,Json.Json>}

type Decision<-R: Data> is Data:
  Completed{result: R}
  FeedbackResponse{preview: Bool, output: Output}

type Live<-C: Data, -I: Data, -V: Data, -F: Data, -A: Data, -R: Data> is Type:
  Live{-E: F -> Data,
       validate: C -> I -> IO(Step<F,E,A>),
       present: Http.Request -> Bool -> I -> V -> List<&2,Issue<F,E>> -> Output,
       action: C -> A -> IO(Result<&2,&2,Issue<F,E>,R>)}

def committed(-F: Data, -E: F -> Data, -R: Data, result: Result<&2,&2,Issue<F,E>,R>, reject: List<&2,Issue<F,E>> -> Output) -> Decision<R>:
  match result:
    case Done{answer}: Completed{answer}
    case Fail{issue}: FeedbackResponse{False{},reject([issue])}

def finish_step(-C: Data, -F: Data, -R: Data, -E: F -> Data, -A: Data,
                scope: Scope, ctx: C, assembled: Maybe<&2,A>, step: Step<F,E,A>,
                present: List<&2,Issue<F,E>> -> Output, action: C -> A -> IO(Result<&2,&2,Issue<F,E>,R>)) -> IO(Decision<R>):
  match scope assembled step:
    case Preview{_} _ Step{_,issues}:
      do IO<Decision<R>>:
        return FeedbackResponse{True{},present(issues)}
    case Submit{} Some{_} Step{Some{account},Nil{}}:
      do IO<Decision<R>>:
        result : Result<&2,&2,Issue<F,E>,R> <- action(ctx,account)
        return committed(F,E,R,result,present)
    case Submit{} _ Step{_,issues}:
      do IO<Decision<R>>:
        return FeedbackResponse{False{},present(issues)}

def execute(~C: Data, ~I: Data, ~V: Data, ~F: Data, ~A: Data, ~R: Data, +ctx: C, request: Http.Request, json: Bool,
            scope: Scope, prepared: Prepared<I,V>, assemble: I -> Maybe<&2,A>, live: Live<C,I,V,F,A,R>) -> IO(Decision<R>):
  match prepared live:
    case Prepared{+input,values} Live{E,validate,present,action}:
      do IO<Decision<R>>:
        step : Step<F,E,A> <- validate(ctx,input)
        finish_step(C,F,R,E,A,scope,ctx,assemble(input),step,present(request,json,input,values),action)

def allowed_fields(fields: List<&2,Text.Field>, +scope: Scope) -> Bool:
  match fields:
    case Nil{}: True{}
    case Text.Field{+name,_} <> rest:
      (String.eq(name,"_csrf") || selected(scope,name)) && allowed_fields(rest,scope)

def selection_valid(+scope: Scope, +fields: List<&2,Text.Field>, allowed: List<&2,String>, closed: Bool) -> Result<&2,&2,String,Scope>:
  valid = allowed_fields(fields,scope) && (Bool.not(closed) || allowed_fields(fields,Preview{allowed}))
  Text.choose(Result<&2,&2,String,Scope>,valid,Done{scope},Fail{"Unexpected form field"})

def request(headers: List<&2,Text.Field>, fields: List<&2,Text.Field>, +allowed: List<&2,String>, closed: Bool) -> Result<&2,&2,String,Scope>:
  do Result<&2,&2,String,Scope>:
    selected : Scope <- scope(headers,allowed)
    selection_valid(selected,fields,allowed,closed)

type Wire is Data:
  Wire{name: String, kind: String, repeated: Bool}

type SubmissionData is Data:
  SubmissionData{values: List<&2,Text.Field>, invalid: List<&2,String>}

def typed(~A: Data, ~X: Data, invalid: List<&2,String>, name: String, checked: Checked<A,X>) -> Checked<A,X>:
  Text.choose(Checked<A,X>,List.contains(~String,~String.eq,invalid,name),Invalid{Malformed{}},checked)

def json_scalar(kind: String, value: Json.Json) -> Maybe<&2,String>:
  match kind value:
    case "string" Json.Str{s}: Some{s}
    case "integer" Json.Number{n}: Some{n}
    case "number" Json.Number{n}: Some{n}
    case "boolean" Json.Boolean{b}: Some{Text.choose(String,b,"true","false")}
    case _ _: None{}

def json_entry(+name: String, value: Maybe<&2,String>, data: SubmissionData) -> SubmissionData:
  match value data:
    case Some{s} SubmissionData{fields,invalid}: SubmissionData{Text.Field{name,s} <> fields,invalid}
    case None{} SubmissionData{fields,invalid}: SubmissionData{fields,name <> invalid}

def json_values(+name: String, +kind: String, xs: List<&2,Json.Json>, data: SubmissionData) -> SubmissionData:
  match xs:
    case Nil{}: data
    case x <> rest: json_entry(name,json_scalar(kind,x),json_values(name,kind,rest,data))

def json_field(+name: String, kind: String, value: Maybe<&2,Json.Json>, many: Bool, data: SubmissionData) -> SubmissionData:
  match value many:
    case None{} _: data
    case Some{Json.Arr{xs}} True{}: json_values(name,kind,xs,data)
    case Some{item} False{}: json_entry(name,json_scalar(kind,item),data)
    case _ _: json_entry(name,None{},data)

def json_fields(wire: List<&2,Wire>, +body: Json.Json) -> SubmissionData:
  match wire:
    case Nil{}: SubmissionData{[],[]}
    case Wire{+name,kind,many} <> rest: json_field(name,kind,Json.field(body,name),many,json_fields(rest,body))

def json_errors(~P: Data, ~M: Data, ~message: P -> M, ~code: M -> String, ~L: Data, ~translate: L -> M -> String, +locale: L,
                items: List<&2,Sigma<&2,&2,String,_ => P>>) -> List<&2,Json.Json>:
  match items:
    case Nil{}: []
    case (field,reason) <> rest:
      +key = message(reason)
      Json.Obj{[("field",Json.Str{field}),("code",Json.Str{code(key)}),("message",Json.Str{translate(locale,key)})]} <>
        json_errors(~P,~M,~message,~code,~L,~translate,locale,rest)

def invalid_names(~P: Data, items: List<&2,Sigma<&2,&2,String,_ => P>>) -> List<&2,String>:
  match items:
    case Nil{}: []
    case (field,_) <> rest: field <> invalid_names(~P,rest)

# Presentation may reuse a whole page. Only the matching POST form may be
# returned as a fragment, and authored HTML is never replaced with an error.
def first_form(left: Maybe<&2,Html.Html>, right: Maybe<&2,Html.Html>) -> Maybe<&2,Html.Html>:
  match left:
    case Some{html}: Some{html}
    case None{}: right

def find_form(nodes: List<&2,Html.Html>, +path: String) -> Maybe<&2,Html.Html>:
  match nodes:
    case Nil{}: None{}
    case Html.Element{"form",+attrs,children} <> rest:
      +target = Text.value_or(Text.lookup(attrs,"action"),"")
      +method = String.to_lower(Text.value_or(Text.lookup(attrs,"method"),""))
      Text.choose(Maybe<&2,Html.Html>,String.eq(method,"post") && String.eq(Text.value_or(List.head(&2,String,String.split(target,'?')),""),path),
        Some{Html.Element{"form",attrs,children}},find_form(rest,path))
    case Html.Element{_,_,children} <> rest: first_form(find_form(children,path),find_form(rest,path))
    case Html.Fragment{children} <> rest: first_form(find_form(children,path),find_form(rest,path))
    case _ <> rest: find_form(rest,path)

# The view owns the message and its DOM id. Associate a control only with
# an element actually present in this form, including custom HTML.
def error_ids(nodes: List<&2,Html.Html>) -> List<&2,Text.Field>:
  match nodes:
    case Nil{}: []
    case Html.Element{_,+attrs,kids} <> rest:
      +name = Text.value_or(Text.lookup(attrs,"data-bwf-error-for"),"")
      +id = Text.value_or(Text.lookup(attrs,"id"),"")
      +tail = List.append(&2,Text.Field,error_ids(kids),error_ids(rest))
      Text.choose(List<&2,Text.Field>,String.is_empty(name) || String.is_empty(id),tail,Text.Field{name,id} <> tail)
    case Html.Fragment{kids} <> rest: List.append(&2,Text.Field,error_ids(kids),error_ids(rest))
    case _ <> rest: error_ids(rest)

def input_attrs(+attrs: List<&2,Text.Field>, +values: List<&2,Text.Field>, ids: List<&2,Text.Field>) -> List<&2,Text.Field>:
  +name = Text.value_or(Text.lookup(attrs,"name"),"")
  +kind = String.to_lower(Text.value_or(Text.lookup(attrs,"type"),"text"))
  +fill = has(values,name) && Bool.not(has(attrs,"value") || List.contains(~String,~String.eq,["hidden","file","password","checkbox","radio","submit","button","image","reset"],kind))
  +bound = Text.choose(List<&2,Text.Field>,fill,Text.Field{"value",Text.value_or(Text.lookup(values,name),"")} <> attrs,attrs)
  +id = Text.value_or(Text.lookup(ids,name),"")
  Text.choose(List<&2,Text.Field>,String.is_empty(id),bound,invalid_attrs(bound,id))

def populate(nodes: List<&2,Html.Html>, +values: List<&2,Text.Field>, +ids: List<&2,Text.Field>) -> List<&2,Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Void{"input",attrs} <> rest:
      Html.Void{"input",input_attrs(attrs,values,ids)} <> populate(rest,values,ids)
    case Html.Element{"textarea",+attrs,Nil{}} <> rest:
      +name = Text.value_or(Text.lookup(attrs,"name"),"")
      Html.Element{"textarea",input_attrs(attrs,[],ids),[Html.BwfTextNode{Text.value_or(Text.lookup(values,name),"")}]} <> populate(rest,values,ids)
    case Html.Element{"ui-field",+attrs,+children} <> rest:
      +invalid = Bool.not(List.is_empty(&2,Text.Field,error_ids(children)) || has(attrs,"invalid"))
      +marked = Text.choose(List<&2,Text.Field>,invalid,Text.Field{"invalid",""} <> attrs,attrs)
      Html.Element{"ui-field",marked,populate(children,values,ids)} <> populate(rest,values,ids)
    case Html.Element{+tag,+attrs,children} <> rest:
      +bound = Text.choose(List<&2,Text.Field>,String.eq(tag,"textarea") || String.eq(tag,"select"),input_attrs(attrs,[],ids),attrs)
      Html.Element{tag,bound,populate(children,values,ids)} <> populate(rest,values,ids)
    case Html.Fragment{children} <> rest:
      Html.Fragment{populate(children,values,ids)} <> populate(rest,values,ids)
    case other <> rest: other <> populate(rest,values,ids)

def fill_page(nodes: List<&2,Html.Html>, +path: String, +values: List<&2,Text.Field>, +errors: List<&2,String>) -> List<&2,Html.Html>:
  match nodes:
    case Nil{}: []
    case Html.Element{"form",+attrs,+children} <> rest:
      +form : Html.Html = Html.Element{"form",attrs,children}
      +marked = Text.choose(List<&2,Text.Field>,List.is_empty(&2,String,errors),attrs,Text.Field{"data-bwf-invalid-form","true"} <> attrs)
      Text.choose(Html.Html,Maybe.is_some(&2,Html.Html,find_form([form],path)),Html.Element{"form",marked,populate(children,values,error_ids(children))},form) <>
        fill_page(rest,path,values,errors)
    case Html.Element{tag,attrs,children} <> rest:
      Html.Element{tag,attrs,fill_page(children,path,values,errors)} <> fill_page(rest,path,values,errors)
    case Html.Fragment{children} <> rest:
      Html.Fragment{fill_page(children,path,values,errors)} <> fill_page(rest,path,values,errors)
    case other <> rest: other <> fill_page(rest,path,values,errors)

def fragment_only(+request: Http.Request) -> Bool:
  Maybe.is_some(&2,String,Http.header(request,"bwf-validate")) ||
    (String.eq(Text.value_or(Http.header(request,"hx-request"),""),"true") &&
      Bool.not(String.eq(Text.value_or(Http.header(request,"hx-history-restore-request"),""),"true")))

def output(json: Bool, api: Unit -> Output, html: Unit -> Output) -> Output:
  match json:
    case True{}: api(Unit{})
    case False{}: html(Unit{})

def choose_html(use: Bool, yes: Unit -> Html.Html, no: Unit -> Html.Html) -> Html.Html:
  match use:
    case True{}: yes(Unit{})
    case False{}: no(Unit{})

def choose_page(request: Http.Request, form: Unit -> Html.Html, page: Unit -> Html.Html) -> Html.Html:
  choose_html(fragment_only(request),form,page)

def from_page(+request: Http.Request, path: String, selected: Unit -> Html.Html, fallback: Unit -> Html.Html) -> Html.Html:
  +host = Text.value_or(Http.header(request,"host"),"")
  +url = Text.value_or(Http.header(request,"hx-current-url"),"")
  +origin = Text.value_or(Http.header(request,"origin"),"")
  +prefix = Text.choose(String,String.starts_with(url,"https://"),"https://","http://") ++ host
  +page = Text.value_or(List.head(&2,String,String.split(Text.value_or(List.head(&2,String,String.split(url,'?')),""),'#')),"")
  choose_html(String.eq(Text.value_or(Http.header(request,"hx-request"),""),"true") && Bool.not(String.is_empty(host)) &&
    (String.is_empty(origin) || String.eq(origin,prefix)) && String.eq(page,prefix ++ path),selected,fallback)

def markup(+request: Http.Request, page: Html.Html, values: List<&2,Text.Field>, errors: List<&2,String>) -> Output:
  +path = Http.request_path(request)
  +nodes = fill_page([page],path,values,errors)
  +fragment = fragment_only(request)
  Markup{Text.choose(Html.Html,fragment,Maybe.default(&2,Html.Html,find_form(nodes,path),Html.Fragment{[]}),Html.Fragment{nodes})}

def raw_values(+name: String, values: List<&2,String>) -> List<&2,Text.Field>:
  match values:
    case Nil{}: []
    case value <> rest: Text.Field{name,value} <> raw_values(name,rest)
