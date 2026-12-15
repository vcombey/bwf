import Base
import ./Parameters.bend as Params
import ./Routes.bend as Routes
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Part is Data:
  Input{}
  Value{}
  Read{}
  Raw{}
  Pattern{}
  Visible{}
  Display{op: String}
  Names{}
  EmptyView{}
  States{}
  Inputs{}
  Values{}
  Reasons{op: String}
  Messages{op: String}
  Rules{}
  Apply{}
  Errors{}
  CheckedValues{}
  Wire{}

def refined(+rule: Json.Json) -> Bool:
  String.eq(Doc.text(Doc.get(rule,"type")),"string") && Bool.not(Doc.exists(Doc.get(rule,"enum"))) &&
    (Doc.exists(Doc.get(rule,"minLength")) || Doc.exists(Doc.get(rule,"maxLength")))

def render_part(part: Part, +member: String, +t: String, +key: String, +tag: String, +field: String, +var: String,
                +secret: Bool, +rule: Json.Json, +many: Bool, +required: Bool, +kind: String, decoder: String,
                +tail: List<&2,String>, +x: String, +e: String, +suffix: String) -> List<&2,String>:
  match part:
    case Visible{}: (member ++ Text.choose(String,secret,": Form.Secret<",": Form.Field<") ++ x ++ ", " ++ e ++ ">") <> tail
    case Names{}: Text.choose(List<&2,String>,secret,tail,("raw_" ++ var) <> tail)
    case EmptyView{}: Text.choose(String,secret,"Form.Secret{Form.Unseen{}}","Form.Field{[],Form.Unseen{}}") <> tail
    case Inputs{}: Text.choose(String,secret,"Form.Secret{_}","Form.Field{" ++ var ++ ",_}") <> tail
    case Values{}: Text.choose(List<&2,String>,secret,tail,("Form.raw_values(" ++ key ++ "," ++ var ++ ")") <> tail)
    case States{}: (Text.choose(String,secret,"Form.Secret{","Form.Field{_,") ++ var ++ "}") <> tail
    case Reasons{op}: ("  " ++ op ++ suffix ++ "Issue{reason: Form.Reason<" ++ x ++ "," ++ e ++ ">}") <> tail
    case Messages{+op}:
      ("Form.summarize(~" ++ x ++ ",~" ++ e ++ ",~" ++ op ++ "Issue<E>,~(r => " ++ op ++ suffix ++ "Issue{r})," ++ key ++ "," ++ var ++ ")") <> tail
    case Rules{}: ("rule_" ++ member ++ ": " ++ t ++ " -> IO(Result<&2,&2," ++ e ++ "," ++ t ++ ">)") <> tail
    case Apply{}:
      ("    +step_" ++ var ++ " : Form.Step<" ++ field ++ ",E," ++ t ++ "> <- Form.transform(~" ++ field ++ ",~E,~" ++ t ++ ",~" ++ x ++ ",~" ++ t ++ "," ++ tag ++ "," ++ var ++ ",rule_" ++ member ++ ")") <> tail
    case Errors{}: ("Form.step_errors(" ++ field ++ ",E," ++ t ++ ",step_" ++ var ++ ")") <> tail
    case CheckedValues{}: ("Form.checked_value(~" ++ field ++ ",~E,~" ++ t ++ ",~" ++ x ++ ",step_" ++ var ++ ")") <> tail
    case Display{op}:
      +status = "Form.state_of(~" ++ t ++ ",~" ++ x ++ ",~" ++ e ++ "," ++ var ++ ",failure_" ++ op ++ "_" ++ member ++ "(~E,issues))"
      (Text.choose(String,secret,"Form.Secret{","Form.Field{raw_" ++ var ++ ",") ++ status ++ "}") <> tail
    case Pattern{}: ("Form.Valid{" ++ var ++ "}") <> tail
    case Input{}: (member ++ ": Form.Checked<" ++ t ++ "," ++ x ++ ">") <> tail
    case Value{}: Text.choose(List<&2,String>,secret,tail,(member ++ ": List<&2,String>") <> tail)
    case Raw{}: Text.choose(List<&2,String>,secret,tail,("Form.raw(source," ++ key ++ ")") <> tail)
    case Wire{}:
      +wire_type = Doc.text(Doc.get(Text.choose(Json.Json,many,Doc.get(rule,"items"),rule),"type"))
      ("Form.Wire{" ++ key ++ "," ++ String.quote(wire_type) ++ "," ++ Text.choose(String,many,"True{}","False{}") ++ "}") <> tail
    case Read{}:
      +read = Routes.read_field(many,required,kind,decoder,key,"item","wire_value")
      +check = "Form.refined(~" ++ kind ++ ",~" ++ x ++ ",Form.selected(scope," ++ key ++ "),Form.raw(source," ++ key ++ "),value => refine_" ++ kind ++ "(value))"
      +plain = "Form.examine(~" ++ t ++ ",source," ++ key ++ "," ++ Text.choose(String,many,"True{}","False{}") ++
        ",+fields => do " ++ Routes.result(t) ++ ":\n" ++ read ++ "    return item, scope)"
      +test = Text.choose(String,refined(rule),Text.choose(String,required,check,"Form.optional_result(~" ++ kind ++ ",~" ++ x ++ "," ++ check ++ ")"),plain)
      ("  +" ++ var ++ " = Form.typed(~" ++ t ++ ",~" ++ x ++ ",invalid," ++ key ++ "," ++ test ++ ")") <> tail

def parts(xs: List<&2, Params.Parameter>, +part: Part, +controls: Json.Json, +field: String, +index: U32) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case Params.Parameter{+label,+member,+kind,_,+decoder,+required,+many, _} <> rest:
      +rule = Doc.get(controls,label)
      +key = String.quote(label)
      +tag = field ++ Routes.uppercase_first(member) ++ "{}"
      +t = Params.type_for(kind,required,many)
      +var = Params.variable(index)
      +secret = Doc.truth(Doc.get(rule,"secret"))
      +tail = parts(rest,part,controls,field,U32.add(index,1))
      render_part(part,member,t,key,tag,field,var,secret,rule,many,required,kind,decoder,tail,
        Text.choose(String,refined(rule),kind ++ "Error","Unit"),"E(" ++ tag ++ ")",Routes.uppercase_first(member))

def record(+name: String, fields: List<&2,String>) -> String:
  "type " ++ name ++ " is Data:\n  " ++ name ++ "{" ++ String.join(fields,", ") ++ "}\n\n"

def helpers(xs: List<&2,Params.Parameter>, +op: String, +field: String, +single: Bool) -> String:
  match xs:
    case Nil{}: ""
    case Params.Parameter{_,+member,_,_,_,_,_, _} <> rest:
      +tag = field ++ Routes.uppercase_first(member)
      +name = "failure_" ++ op ++ "_" ++ member
      "def " ++ name ++ "(~E: " ++ field ++ " -> Data, issues: List<&2,Form.Issue<" ++ field ++ ",E>>) -> Maybe<&2,E(" ++ tag ++ "{})>:\n" ++
      "  match issues:\n    case Nil{}: None{}\n    case Form.Business{" ++ tag ++ "{},error} <> _: Some{error}\n" ++
      Text.choose(String,single,"","    case _ <> rest: " ++ name ++ "(~E,rest)\n") ++ "\n" ++ helpers(rest,op,field,single)

def view(+op: String, +field: String, +xs: List<&2,Params.Parameter>, +controls: Json.Json) -> String:
  +view = op ++ "View"
  +family = field ++ " -> Data"
  +args = String.join(Params.arguments(List.length(&2,Params.Parameter,xs),0),", ")
  +pair = "Sigma<&2,&2,String,_ => " ++ op ++ "Issue<E>>"
  "def no_" ++ op ++ "_errors(field: " ++ field ++ ") -> Data:\n  Empty\n\n" ++
    "type " ++ view ++ "<-E: " ++ family ++ "> is Data:\n  " ++ view ++ "{" ++ String.join(parts(xs,Visible{},controls,field,0),", ") ++ "}\n\n" ++
    "type " ++ op ++ "Issue<-E: " ++ family ++ "> is Data:\n" ++ String.join(parts(xs,Reasons{op},controls,field,0),"\n") ++ "\n\n" ++
    "def empty_" ++ op ++ "(~E: " ++ family ++ ") -> " ++ view ++ "<E>:\n  " ++ view ++ "{" ++ String.join(parts(xs,EmptyView{},controls,field,0),", ") ++ "}\n\n" ++
    "def view_" ++ op ++ "(~E: " ++ family ++ ", input: " ++ op ++ "Input, values: " ++ op ++ "Values, +issues: List<&2,Form.Issue<" ++ field ++ ",E>>) -> " ++ view ++ "<E>:\n" ++
    "  " ++ op ++ "Input{" ++ args ++ "} = input\n  " ++ op ++ "Values{" ++ String.join(parts(xs,Names{},controls,field,0),", ") ++ "} = values\n" ++
    "  " ++ view ++ "{" ++ String.join(parts(xs,Display{op},controls,field,0),", ") ++ "}\n\n" ++
    "def values_" ++ op ++ "(~E: " ++ family ++ ", form: " ++ view ++ "<E>) -> List<&2,Text.Field>:\n" ++
    "  " ++ view ++ "{" ++ String.join(parts(xs,Inputs{},controls,field,0),", ") ++ "} = form\n" ++
    "  List.concat(&2,Text.Field,[" ++ String.join(parts(xs,Values{},controls,field,0),", ") ++ "])\n\n" ++
    "def issues_" ++ op ++ "(~E: " ++ family ++ ", form: " ++ view ++ "<E>) -> List<&2," ++ pair ++ ">:\n" ++
    "  " ++ view ++ "{" ++ String.join(parts(xs,States{},controls,field,0),", ") ++ "} = form\n" ++
    "  List.concat(&2," ++ pair ++ ",[" ++ String.join(parts(xs,Messages{op},controls,field,0),",\n    ") ++ "])\n\n"

def prepare(symbol: String, +op: String, +body: String, +xs: List<&2, Params.Parameter>, +controls: Json.Json) -> String:
  +field = body ++ "Field"
  +input = op ++ "Input"
  +values = op ++ "Values"
  +args = String.join(Params.arguments(List.length(&2,Params.Parameter,xs),0),", ")
  +validation = op ++ "Validation(E)"
  record(input,parts(xs,Input{},controls,field,0)) ++ record(values,parts(xs,Value{},controls,field,0)) ++
    helpers(xs,op,field,Nat.is_eq(List.length(&2,Params.Parameter,xs),1n)) ++ view(op,field,xs,controls) ++
    "def assemble_" ++ op ++ "(input: " ++ input ++ ") -> Maybe<&2," ++ body ++ ">:\n" ++
    "  match input:\n    case " ++ input ++ "{" ++ String.join(parts(xs,Pattern{},controls,field,0),", ") ++ "}: Some{" ++ body ++ "{" ++ args ++ "}}\n    case _: None{}\n\n" ++
    "def " ++ op ++ "Validation(-E: " ++ field ++ " -> Data) -> Data:\n  Form.Step<" ++ field ++ ",E," ++ body ++ ">\n\n" ++
    "def fields_" ++ op ++ "(~E: " ++ field ++ " -> Data, input: " ++ input ++ ", " ++ String.join(parts(xs,Rules{},controls,field,0),", ") ++ ") -> IO(" ++ validation ++ "):\n" ++
    "  " ++ input ++ "{" ++ args ++ "} = input\n  do IO<" ++ validation ++ ">:\n" ++
    String.join(parts(xs,Apply{},controls,field,0),"\n") ++ "\n" ++
    "    return Form.Step{assemble_" ++ op ++ "(" ++ input ++ "{" ++ String.join(parts(xs,CheckedValues{},controls,field,0),", ") ++ "}),\n" ++
    "      List.concat(&2,Form.Issue<" ++ field ++ ",E>,[" ++ String.join(parts(xs,Errors{},controls,field,0),", ") ++ "])}\n\n" ++
    "def wire_" ++ op ++ "() -> List<&2,Form.Wire>:\n  [" ++ String.join(parts(xs,Wire{},controls,field,0),", ") ++ "]\n\n" ++
    "def prepare_" ++ op ++ "(+source: List<&2,Text.Field>, +scope: Form.Scope, +invalid: List<&2,String>) -> Form.Prepared<" ++ input ++ "," ++ values ++ ">:\n" ++
    String.join(parts(xs,Read{},controls,field,0),"\n") ++
    "\n  Form.Prepared{" ++ input ++ "{" ++ args ++ "},\n    " ++ values ++ "{" ++ String.join(parts(xs,Raw{},controls,field,0),", ") ++ "}}"

def support() -> String:
  "type BoundForm<-C: Data, -I: Data, -V: Data, -F: Data, -A: Data, -R: Data> is Type:\n" ++
  "  BoundForm{live: Contract.Representation -> Bool -> Form.Live<C,I,V,F,A,R>,\n" ++
  "            page: C -> Html.Html -> IO(Form.Decision<R>)}\n" ++
  "\n" ++
  "def keep_page(-R: Data, html: Html.Html) -> IO(Form.Decision<R>):\n" ++
  "  do IO<Form.Decision<R>>:\n" ++
  "    return Form.FeedbackResponse{False{},Form.Markup{html}}\n" ++
  "\n" ++
  "def load_page(-R: Data, load: Html.Html -> IO(R), html: Html.Html) -> IO(Form.Decision<R>):\n" ++
  "  do IO<Form.Decision<R>>:\n" ++
  "    reply : R <- load(html)\n" ++
  "    return Form.Completed{reply}\n" ++
  "\n" ++
  "def feedback_page(-R: Data, fragment: Bool, decision: Form.Decision<R>, page: Html.Html -> IO(Form.Decision<R>)) -> IO(Form.Decision<R>):\n" ++
  "  match fragment decision:\n" ++
  "    case False{} Form.FeedbackResponse{False{},Form.Markup{html}}: page(html)\n" ++
  "    case _ other:\n" ++
  "      do IO<Form.Decision<R>>:\n" ++
  "        return other\n" ++
  "\n" ++
  "def array_response(~R: Data, decision: Form.Decision<R>, fragment: Bool, encode: R -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  match decision:\n" ++
  "    case Form.FeedbackResponse{False{},Form.ValidationJson{errors}}:\n" ++
  "      do IO<Controller.Response>:\n" ++
  "        return Contract.json(422,Json.Arr{errors})\n" ++
  "    case other: Contract.decided(~R,other,fragment,encode)\n\n" ++
  "def finish_array_form(~R: Data, effect: IO(Form.Decision<R>), fragment: Bool, encode: R -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  do IO<Controller.Response>:\n" ++
  "    decision : Form.Decision<R> <- effect\n" ++
  "    array_response(~R,decision,fragment,encode)\n\n" ++
  "def submit_form(~C: Data, ~I: Data, ~V: Data, ~F: Data, ~A: Data, ~R: Data,\n" ++
  "                +ctx: C, wire: Http.Request, +format: Contract.Representation, +fragment: Bool, scope: Form.Scope,\n" ++
  "                prepared: Form.Prepared<I,V>, assemble: I -> Maybe<&2,A>, form: BoundForm<C,I,V,F,A,R>) -> IO(Form.Decision<R>):\n" ++
  "  BoundForm{live,page} = form\n" ++
  "  do IO<Form.Decision<R>>:\n" ++
  "    outcome : Form.Decision<R> <- Form.execute(~C,~I,~V,~F,~A,~R,ctx,wire,Contract.json_format(format),scope,prepared,assemble,live(format,fragment))\n" ++
  "    feedback_page(R,fragment,outcome,page(ctx))"

def signature(+name: String, +body: String, context: String, reply: String) -> String:
  "BoundForm<" ++ context ++ ", " ++ name ++ "Input, " ++ name ++ "Values, " ++ body ++ "Field, " ++ body ++ ", " ++ reply ++ ">"

def share(value: String) -> String:
  +x = value
  "+" ++ x ++ " = " ++ x ++ "\n  "

def controller(+name: String, +body: String, +context: String, +reply: String, +extra: List<&2,String>) -> String:
  +vars = Params.arguments(List.length(&2,String,extra),0)
  +args = String.join("ctx" <> vars,", ")
  +parameters = String.join(context <> extra," -> ") ++ " -> "
  +prefix = String.join(Doc.map2(~String,~String,~(x => x ++ " => "),vars),"")
  +sharing = String.join(Doc.map2(~String,~String,~share,vars),"")
  +input = name ++ "Input"
  +result = name ++ "Result(E)"
  +field = body ++ "Field"
  +validate = parameters ++ input ++ " -> IO(" ++ name ++ "Validation(E))"
  +act = parameters ++ body ++ " -> IO("
  +e = "E: " ++ field ++ " -> Data"
  +page = parameters ++ "Html.Html -> IO(Form.Decision<" ++ reply ++ ">)"
  +view = "Http.Request -> Bool -> " ++ name ++ "View<E> -> Form.Output"
  "def " ++ name ++ "Result(-" ++ e ++ ") -> Data:\n  Result<&2,&2,Form.Issue<" ++ field ++ ",E>," ++ reply ++ ">\n\n" ++
  "def default_" ++ name ++ "(~" ++ e ++ ") -> " ++ validate ++ ":\n  _ => " ++ String.join(Doc.map2(~String,~String,~(_ => "_ => "),vars),"") ++ "input =>\n" ++
  "    do IO<" ++ name ++ "Validation(E)>:\n      return Form.Step{assemble_" ++ name ++ "(input),[]}\n\n" ++
  "def accept_" ++ name ++ "(~" ++ e ++ ", action: " ++ act ++ reply ++ ")) -> " ++ act ++ result ++ "):\n" ++
  "  ctx => " ++ prefix ++ "body => Form.success(~" ++ field ++ ",~E,~" ++ reply ++ ",action(" ++ args ++ ",body))\n\n" ++
  "def default_page_" ++ name ++ "() -> " ++ page ++ ":\n  _ => " ++ prefix ++ "keep_page(" ++ reply ++ ")\n\n" ++
  "def rejected_page_" ++ name ++ "(load: " ++ parameters ++ "Html.Html -> IO(" ++ reply ++ ")) -> " ++ page ++ ":\n  ctx => " ++ prefix ++ "load_page(" ++ reply ++ ",load(" ++ args ++ "))\n\n" ++
  "def bind_" ++ name ++ "(~" ++ e ++ ", validate: " ++ validate ++ ", present: " ++ view ++ ", action: Contract.Representation -> Bool -> " ++ act ++ result ++ "), page: " ++ page ++ ") -> " ++ name ++ "FormHandler:\n" ++
  "  " ++ prefix ++ sharing ++ "BoundForm{format => fragment => Form.Live{E,ctx => input => validate(" ++ args ++ ",input),\n" ++
  "    wire => json => input => values => issues => present(wire,json,view_" ++ name ++ "(~E,input,values,issues)),ctx => body => action(format,fragment," ++ args ++ ",body)},\n    ctx => page(" ++ args ++ ")}\n\n"

def boolean(value: Bool) -> String:
  Text.choose(String,value,"True{}","False{}")

def submitted(fields: List<&2, Params.Parameter>, body: String, form: Bool, json: Bool) -> String:
  +input = Routes.posted(fields,body,"fields")
  Text.choose(String,form && Bool.not(String.eq(input,"fields")),Text.choose(String,json,
    "Text.choose(List<&2,Text.Field>,String.eq(String.to_lower(String.trim(Text.value_or(List.head(&2,String,String.split(Text.value_or(Http.header(wire,\"content-type\"),\"\"),';')),\"\"))),\"application/x-www-form-urlencoded\")," ++ input ++ ",fields)",input),"fields")

def invoke(+name: String, +body: String, +context: String, +reply: String, +fields: List<&2, Params.Parameter>, +closed: Bool,
           +args: String, +options: Json.Json, page_context: String) -> String:
  +handler = Text.choose(String,String.is_empty(args),"handler","handler(" ++ args ++ ")")
  +json = Doc.truth(Doc.get(options,"json"))
  +html = Doc.truth(Doc.get(options,"html"))
  +format = Text.choose(String,json && html,"representation",Text.choose(String,json,"Accept.Json{}","Accept.Html{}"))
  +source = submitted(fields,body,Doc.truth(Doc.get(options,"form")),Doc.truth(Doc.get(options,"jsonBody")))
  +names = "[" ++ String.join(Params.labels(fields),", ") ++ "]"
  +public = String.eq(context,"Controller.Config")
  +signed = String.eq(context,"Controller.SignedIn")
  +finish = Text.choose(String,Doc.truth(Doc.get(options,"arrayErrors")),"finish_array_form","Contract.finish_form")
  +run = "wrap(" ++ page_context ++ ", wire, " ++ finish ++ "(~" ++ reply ++ ",\n      submit_form(~" ++ context ++ ",~" ++ name ++ "Input,~" ++ name ++ "Values,~" ++ body ++ "Field,~" ++ body ++ ",~" ++ reply ++ ",\n" ++
    "        " ++ Text.choose(String,public,"config","context") ++ ", wire, " ++ format ++ ", fragment, scope, prepare_" ++ name ++ "(" ++ source ++ ",scope,invalid), assemble_" ++ name ++ ", " ++ handler ++ "),fragment,render_" ++ reply ++ "))"
  +input = Text.choose(String,public,
    "Contract.public_validation(wire,wire_" ++ name ++ "()," ++ names ++ "," ++ boolean(closed) ++ ",",
    "Contract.validation_input(config,wire," ++ boolean(Doc.truth(Doc.get(options,"form"))) ++ "," ++ boolean(Doc.truth(Doc.get(options,"jsonBody"))) ++ ",wire_" ++ name ++ "()," ++ names ++ "," ++ boolean(closed) ++ "," ++ Text.choose(String,signed,"session","+context") ++ " => ")
  +call = input ++ "+fields => invalid => +scope =>\n    " ++ Text.choose(String,signed,"Controller.require_user(session,+context => " ++ run ++ ")",run) ++ ")"
  Text.choose(String,json && html,"Contract.with_representation(wire, +representation => Contract.negotiated_htmx(representation,wire,+fragment => " ++ call ++ "))",
    Text.choose(String,json,"Contract.only_json(wire,+fragment => " ++ call ++ ")", "+fragment = Contract.fragment_requested(wire)\n  Contract.htmx_response(fragment," ++ call ++ ")"))
