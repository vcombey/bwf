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
  Prefill{}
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
    case Prefill{}: Text.choose(String,secret,var,"prefill_field(" ++ x ++ "," ++ e ++ "," ++ var ++ ",raw_" ++ var ++ ")") <> tail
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
    "def prefill_" ++ op ++ "(~E: " ++ family ++ ", form: " ++ view ++ "<E>, defaults: " ++ op ++ "Values) -> " ++ view ++ "<E>:\n" ++
    "  " ++ view ++ "{" ++ args ++ "} = form\n  " ++ op ++ "Values{" ++ String.join(parts(xs,Names{},controls,field,0),", ") ++ "} = defaults\n" ++
    "  " ++ view ++ "{" ++ String.join(parts(xs,Prefill{},controls,field,0),", ") ++ "}\n\n" ++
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
  "def prefill_field(-X: Data, -E: Data, field: Form.Field<X,E>, defaults: List<&2,String>) -> Form.Field<X,E>:\n" ++
  "  match field:\n    case Form.Field{Nil{},Form.Unseen{}}: Form.Field{defaults,Form.Unseen{}}\n    case other: other\n\n" ++
  "type FormPresentation is Type:\n" ++
  "  InlineForm{output: Form.Output}\n" ++
  "  FormPage{response: IO(Controller.Response)}\n" ++
  "\n" ++
  "type LiveForm<-C: Data, -I: Data, -V: Data, -F: Data, -A: Data, -R: Data> is Type:\n" ++
  "  LiveForm{-E: F -> Data,\n" ++
  "    validate: C -> I -> IO(Form.Step<F,E,A>),\n" ++
  "    present: Controller.Config -> Http.Request -> Bool -> I -> V -> List<&2,Form.Issue<F,E>> -> FormPresentation,\n" ++
  "    action: C -> A -> IO(Result<&2,&2,Form.Issue<F,E>,R>)}\n" ++
  "\n" ++
  "def form_output(json: Bool, api: Unit -> FormPresentation, html: Unit -> FormPresentation) -> FormPresentation:\n" ++
  "  match json:\n" ++
  "    case True{}: api(Unit{})\n" ++
  "    case False{}: html(Unit{})\n" ++
  "\n" ++
  "def inline_response(arrays: Bool, preview: Bool, fragment: Bool, output: Form.Output) -> Controller.Response:\n" ++
  "  match arrays preview output:\n" ++
  "    case True{} False{} Form.ValidationJson{errors}: Contract.json(422,Json.Arr{errors})\n" ++
  "    case _ _ _: Contract.validation_response(preview,fragment,output)\n" ++
  "\n" ++
  "def present_form(arrays: Bool, preview: Bool, fragment: Bool, view: FormPresentation,\n" ++
  "                 wrap: IO(Controller.Response) -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  match view:\n" ++
  "    case FormPage{response}: response\n" ++
  "    case InlineForm{output}: wrap(IO.pure(Controller.Response,inline_response(arrays,preview,fragment,output)))\n" ++
  "\n" ++
  "def form_result(-F: Data, -E: F -> Data, -R: Data, result: Result<&2,&2,Form.Issue<F,E>,R>,\n" ++
  "                reject: List<&2,Form.Issue<F,E>> -> FormPresentation, arrays: Bool, fragment: Bool,\n" ++
  "                wrap: IO(Controller.Response) -> IO(Controller.Response), encode: R -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  match result:\n" ++
  "    case Done{answer}: wrap(encode(answer))\n" ++
  "    case Fail{issue}: present_form(arrays,False{},fragment,reject([issue]),wrap)\n" ++
  "\n" ++
  "def submit_form(-F: Data, -E: F -> Data, -A: Data, -R: Data, scope: Form.Scope,\n" ++
  "                assembled: Maybe<&2,A>, step: Form.Step<F,E,A>, present: List<&2,Form.Issue<F,E>> -> FormPresentation,\n" ++
  "                action: A -> IO(Result<&2,&2,Form.Issue<F,E>,R>), arrays: Bool, fragment: Bool,\n" ++
  "                wrap: IO(Controller.Response) -> IO(Controller.Response), encode: R -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  match scope assembled step:\n" ++
  "    case Form.Preview{_} _ Form.Step{_,issues}: present_form(arrays,True{},fragment,present(issues),wrap)\n" ++
  "    case Form.Submit{} Some{_} Form.Step{Some{value},Nil{}}:\n" ++
  "      do IO<Controller.Response>:\n" ++
  "        result : Result<&2,&2,Form.Issue<F,E>,R> <- action(value)\n" ++
  "        form_result(F,E,R,result,present,arrays,fragment,wrap,encode)\n" ++
  "    case Form.Submit{} _ Form.Step{_,issues}: present_form(arrays,False{},fragment,present(issues),wrap)\n" ++
  "\n" ++
  "def execute_form(~C: Data, ~I: Data, ~V: Data, ~F: Data, ~A: Data, -R: Data, config: Controller.Config, +ctx: C,\n" ++
  "                 wire: Http.Request, json: Bool, scope: Form.Scope, prepared: Form.Prepared<I,V>, assemble: I -> Maybe<&2,A>,\n" ++
  "                 live: LiveForm<C,I,V,F,A,R>, arrays: Bool, fragment: Bool,\n" ++
  "                 wrap: IO(Controller.Response) -> IO(Controller.Response), encode: R -> IO(Controller.Response)) -> IO(Controller.Response):\n" ++
  "  match prepared live:\n" ++
  "    case Form.Prepared{+input,values} LiveForm{E,validate,present,action}:\n" ++
  "      do IO<Controller.Response>:\n" ++
  "        step : Form.Step<F,E,A> <- validate(ctx,input)\n" ++
  "        submit_form(F,E,A,R,scope,assemble(input),step,present(config,wire,json,input,values),action(ctx),arrays,fragment,wrap,encode)"

def signature(+name: String, +body: String, context: String, reply: String, +indexed: Bool) -> String:
  Text.choose(String,indexed,"@format:","") ++ "Contract.Representation -> LiveForm<" ++ context ++ ", " ++ name ++ "Input, " ++ name ++ "Values, " ++ body ++ "Field, " ++ body ++ ", " ++ reply ++ Text.choose(String,indexed,"<format>","") ++ ">"

def share(value: String) -> String:
  +x = value
  "+" ++ x ++ " = " ++ x ++ "\n  "

def controller(+name: String, +body: String, +context: String, family: String, +extra: List<&2,String>, +indexed: Bool) -> String:
  +reply = family ++ Text.choose(String,indexed,"<format>","")
  +index = Text.choose(String,indexed,", -format: Contract.Representation","")
  +argument = Text.choose(String,indexed,", format","")
  +vars = Params.arguments(List.length(&2,String,extra),0)
  +args = String.join("ctx" <> vars,", ")
  +parameters = String.join(context <> extra," -> ") ++ " -> "
  +prefix = String.join(Doc.map2(~String,~String,~(x => x ++ " => "),vars),"")
  +sharing = String.join(Doc.map2(~String,~String,~share,vars),"")
  +input = name ++ "Input"
  +result = name ++ "Result(E" ++ argument ++ ")"
  +field = body ++ "Field"
  +validate = parameters ++ input ++ " -> IO(" ++ name ++ "Validation(E))"
  +act = parameters ++ body ++ " -> IO("
  +e = "E: " ++ field ++ " -> Data"
  +view = "Controller.Config -> Http.Request -> Bool -> " ++ name ++ "View<E> -> FormPresentation"
  "def " ++ name ++ "Result(-" ++ e ++ index ++ ") -> Data:\n  Result<&2,&2,Form.Issue<" ++ field ++ ",E>," ++ reply ++ ">\n\n" ++
  "def default_" ++ name ++ "(~" ++ e ++ ") -> " ++ validate ++ ":\n  _ => " ++ String.join(Doc.map2(~String,~String,~(_ => "_ => "),vars),"") ++ "input =>\n" ++
  "    do IO<" ++ name ++ "Validation(E)>:\n      return Form.Step{assemble_" ++ name ++ "(input),[]}\n\n" ++
  "def accept_" ++ name ++ "(~" ++ e ++ index ++ ", action: " ++ act ++ reply ++ ")) -> " ++ act ++ result ++ "):\n" ++
  "  ctx => " ++ prefix ++ "body => IO.bind(" ++ reply ++ "," ++ result ++ ",action(" ++ args ++ ",body), value => IO.pure(" ++ result ++ ",Done{value}))\n\n" ++
  "def bind_" ++ name ++ "(~" ++ e ++ ", validate: " ++ validate ++ ", present: " ++ view ++ ", action: " ++ Text.choose(String,indexed,"@format:","") ++ "Contract.Representation -> " ++ act ++ result ++ ")) -> " ++ name ++ "FormHandler:\n" ++
  "  " ++ prefix ++ sharing ++ "format => LiveForm{E,ctx => input => validate(" ++ args ++ ",input),\n" ++
  "    config => wire => json => input => values => issues => present(config,wire,json,view_" ++ name ++ "(~E,input,values,issues)),ctx => body => action(format," ++ args ++ ",body)}\n\n"

def boolean(value: Bool) -> String:
  Text.choose(String,value,"True{}","False{}")

def submitted(fields: List<&2, Params.Parameter>, body: String, form: Bool, json: Bool) -> String:
  +input = Routes.posted(fields,body,"fields")
  Text.choose(String,form && Bool.not(String.eq(input,"fields")),Text.choose(String,json,
    "Text.choose(List<&2,Text.Field>,String.eq(String.to_lower(String.trim(Text.value_or(List.head(&2,String,String.split(Text.value_or(Http.header(wire,\"content-type\"),\"\"),';')),\"\"))),\"application/x-www-form-urlencoded\")," ++ input ++ ",fields)",input),"fields")

def encoder(+reply: String, +indexed: Bool, html: Bool, format: String) -> String:
  +args = Text.choose(String,indexed,format ++ ", ","") ++ "result"
  Text.choose(String,html,"result => render_requested_" ++ reply ++ "(fragment, " ++ args ++ ")",
    Text.choose(String,indexed,"result => render_" ++ reply ++ "(" ++ args ++ ")","render_" ++ reply))

def invoke(+name: String, +body: String, +context: String, +reply: String, +fields: List<&2, Params.Parameter>, +closed: Bool,
           +args: String, +options: Json.Json, page_context: String, +indexed: Bool, has_html: Bool) -> String:
  +handler = Text.choose(String,String.is_empty(args),"handler","handler(" ++ args ++ ")")
  +json = Doc.truth(Doc.get(options,"json"))
  +html = Doc.truth(Doc.get(options,"html"))
  +format = Text.choose(String,json && html,"representation",Text.choose(String,json,"Accept.Json{}","Accept.Html{}"))
  +source = submitted(fields,body,Doc.truth(Doc.get(options,"form")),Doc.truth(Doc.get(options,"jsonBody")))
  +names = "[" ++ String.join(Params.labels(fields),", ") ++ "]"
  +public = String.eq(context,"Controller.Config")
  +signed = String.eq(context,"Controller.SignedIn")
  +arrays = boolean(Doc.truth(Doc.get(options,"arrayErrors")))
  +result = reply ++ Text.choose(String,indexed,"<" ++ format ++ ">","")
  +encode = encoder(reply,indexed,has_html,format)
  +run = "execute_form(~" ++ context ++ ",~" ++ name ++ "Input,~" ++ name ++ "Values,~" ++ body ++ "Field,~" ++ body ++ "," ++ result ++ ",config,\n      " ++
    Text.choose(String,public,"config","context") ++ ", wire, Contract.json_format(" ++ format ++ "), scope, prepare_" ++ name ++ "(" ++ source ++ ",scope,invalid), assemble_" ++ name ++ ", " ++ handler ++ "(" ++ format ++ ")," ++ arrays ++ ",fragment,wrap(" ++ page_context ++ ",wire)," ++ encode ++ ")"
  +input = Text.choose(String,public,
    "Contract.public_validation(wire,wire_" ++ name ++ "()," ++ names ++ "," ++ boolean(closed) ++ ",",
    "Contract.validation_input(config,wire," ++ boolean(Doc.truth(Doc.get(options,"form"))) ++ "," ++ boolean(Doc.truth(Doc.get(options,"jsonBody"))) ++ ",wire_" ++ name ++ "()," ++ names ++ "," ++ boolean(closed) ++ "," ++ Text.choose(String,signed,"session","+context") ++ " => ")
  +call = input ++ "+fields => invalid => +scope =>\n    " ++ Text.choose(String,signed,"Controller.require_user(session,+context => " ++ run ++ ")",run) ++ ")"
  Text.choose(String,json && html,"Contract.with_representation(wire, +representation => Contract.negotiated_htmx(representation,wire,+fragment => " ++ call ++ "))",
    Text.choose(String,json,"Contract.only_json(wire,+fragment => " ++ call ++ ")", "+fragment = Contract.fragment_requested(wire)\n  Contract.htmx_response(fragment," ++ call ++ ")"))
