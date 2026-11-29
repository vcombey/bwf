import Base
import ../Tooling/SourceText.bend as SourceText
import ./Emit.bend as Emit
import ./Scope.bend as Scope
import ./QueryCompile.bend as Compile
import ./Arrays.bend as Arrays
import ../SqlSyntax/Declarations.bend as Declarations
import ../SqlSyntax/Parser.bend as P
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Build is Data:
  Build{suffix: String, execution: Emit.Execution, is_constraints: Bool, hints: List<&2, Compile.Hint>,
        record: Maybe<&2, Compile.Record>}

type SourceQuery is Data:
  SourceQuery{build: Build, sql: String}

type Context is Data:
  Context{path: String, name: String, source: String, syntax: String, definitions: List<&2, Declarations.Function>,
          sessions: List<&2,Json.Json>, contexts: Json.Json, records: Json.Json}

type Binding is Data:
  Binding{session: String, name: String, kind: String}

type State is Data:
  State{blocks: List<&2,P.Query>, offset: Nat, index: Nat, pieces: List<&2,String>, definitions: List<&2,String>,
        locations: List<&2,Sigma<&2,&2,String,_ => Json.Json>>, inferred: List<&2,Binding>}

type Step is Data:
  Finished{output: Json.Json}
  Invalid{message: String}
  Generate{query: SourceQuery, next: State, scope: String, binding: String, record: String, at: String, args: List<&2,P.Parameter>}

def fields(bindings: List<&2,Binding>, +session: String) -> List<&2,Text.Field>:
  match bindings:
    case Nil{}: []
    case Binding{key,name,kind} <> more:
      +rest = fields(more,session)
      Text.choose(List<&2,Text.Field>,String.eq(key,session), Text.Field{name,kind} <> rest,rest)

def hints(args: List<&2,P.Parameter>, +vars: List<&2,Text.Field>) -> List<&2,Compile.Hint>:
  match args:
    case Nil{}: []
    case P.Parameter{expr,_} <> rest: Scope.hint(expr,vars) <> hints(rest,vars)

def expressions(args: List<&2,P.Parameter>) -> List<&2,String>:
  match args:
    case Nil{}: []
    case P.Parameter{expr,_} <> rest: ("(" ++ expr ++ ")") <> expressions(rest)

def positions(args: List<&2,P.Parameter>, +path: String, +source: String) -> List<&2,Json.Json>:
  match args:
    case Nil{}: []
    case P.Parameter{_,pos} <> rest: Json.Str{SourceText.at(path,source,pos)} <> positions(rest,path,source)

def vars(count: Nat, +i: Nat) -> List<&2,String>:
  match count:
    case 0n: []
    case 1n+n: ("field_" ++ Nat.show(i)) <> vars(n,Nat.add(i,1n))

def record_args(+record: String, constructor: String, n: Nat) -> List<&2,String>:
  +names = vars(n,0n)
  body = constructor ++ "{" ++ String.join(names,", ") ++ "}"
  ["~" ++ record, "~(" ++ String.join(List.append(&2,String,names,[body])," => ") ++ ")"]

def newline_count(text: String) -> Nat:
  match text:
    case SNil{}: 0n
    case SCon{'\n', tail}: 1n+newline_count(tail)
    case SCon{_, tail}: newline_count(tail)

def between(+source: String, +lo: Nat, hi: Nat) -> String:
  String.take(String.drop(source,lo),Nat.sub(hi,lo))

def trim_horizontal(text: String) -> String:
  String.reverse(Lex.text(Lex.rest(Lex.token(Lex.Cursor{String.reverse(text),0n},Lex.Horizontal{}))))

def before_arrow(text: String) -> String:
  # The scanner accepts a binding only when the line prefix ends in '<-'.
  +trim = trim_horizontal(text)
  trim_horizontal(String.take(trim,Nat.sub(String.length(trim),2n)))

def prepend_record(+before: String, +name: String, suffix: String, +record: String, bound: Bool) -> String:
  Lex.select(String,bound, _ =>
    before_arrow(before) ++ " : " ++ name ++ ".result_" ++ suffix ++
      Text.choose(String,String.is_empty(record),"","(~" ++ record ++ ")") ++ " <- ", _ => before)

def resolved_database(explicit: String, sources: List<&2,String>) -> Result<&2,&2,String,String>:
  match explicit sources:
    case SNil{} context <> Nil{}: Done{context}
    case SNil{} _: Fail{"SQL needs one controller context or sql(database_expression)"}
    case _ _: Done{explicit}

def database(mode: Emit.Execution, explicit: String, contexts: List<&2,String>) -> Result<&2,&2,String,String>:
  match mode:
    case Emit.Database{}: resolved_database(explicit,contexts)
    case _: Done{""}

def exec_mode(bind: String, db: String, scope: String) -> Emit.Execution:
  match bind db scope:
    case SNil{} _ _: Emit.Statement{}
    case _ SNil{} SCon{_,_}: Emit.Session{}
    case _ _ _: Emit.Database{}

type Row is Data:
  Row{constructor: String, fields: List<&2,String>}

def row(name: String, value: Json.Json) -> Result<&2,&2,String,Maybe<&2,Row>>:
  match name value:
    case SNil{} _: Done{None{}}
    case _ Json.Str{message}: Fail{message}
    case _ Json.Arr{Json.Str{ctor} <> Json.Arr{names} <> Nil{}}: Done{Some{Row{ctor,Doc.strings(names)}}}
    case _ _: Fail{"Unknown SQL record " ++ name}

def record(name: String, r: Maybe<&2,Row>) -> Maybe<&2,Compile.Record>:
  match r:
    case None{}: None{}
    case Some{Row{_,fields}}: Some{Compile.Record{name,fields}}

def captures(name: String, r: Maybe<&2,Row>) -> List<&2,String>:
  match r:
    case None{}: []
    case Some{Row{ctor,fields}}: record_args(name,ctor,List.length(&2,String,fields))

def session_key(mode: Emit.Execution, key: String) -> String:
  match mode:
    case Emit.Session{}: key
    case _: ""

def possible(value: Result<&2,&2,String,Step>, context: String) -> Step:
  match value:
    case Done{step}: step
    case Fail{error}: Invalid{context ++ ": " ++ error}

def context_vars(definition: Scope.Def, syntax: String, start: Nat, known: List<&2,Text.Field>) -> List<&2,Text.Field>:
  Scope.Def{end,scope} = definition
  Scope.add_unique(Scope.locals(String.lines(between(syntax,end,start)),List.append(&2,Text.Field,known,scope)),[])

def query(context: Context, state: State, block: P.Query, rest: List<&2,P.Query>) -> Step:
  Context{+path,+module,+source,+syntax,defs,sessions,controllers,records} = context
  State{_,previous,+index,pieces,code,sites,+known} = state
  P.Query{+start,+end,P.Body{+tokens,+args,_},+db,+bind,+record_name} = block
  +place = SourceText.at(path,source,start)
  +scope = Scope.session(syntax,start,sessions)
  +mode = exec_mode(bind,db,scope)
  +parameters = context_vars(Scope.definition(defs,start),syntax,start,fields(known,scope))
  +suffix = Nat.show(index)
  +label = module ++ ".query_" ++ suffix
  +shapes = hints(args,parameters)
  before = prepend_record(between(source,previous,start),module,suffix,record_name,Bool.not(String.is_empty(bind)))
  possible(do Result<&2,&2,String,Step>:
    +layout : Maybe<&2,Row> <- row(record_name,Doc.get(records,record_name))
    +database_arg : String <- database(mode,db,Scope.databases(parameters,controllers))
    +inputs : List<&2,String> = List.append(&2,String,captures(record_name,layout),
      List.append(&2,String,Text.choose(List<&2,String>,String.is_empty(database_arg),[],[database_arg]),expressions(args)))
    +replacement : String = label ++ "(" ++ String.join(inputs,", ") ++ ")"
    padding : String = String.repeat("\n",Nat.sub(newline_count(between(source,start,end)),newline_count(replacement)))
    next : State = State{rest,end,Nat.add(index,1n),(before ++ replacement ++ padding) <> pieces,code,
      (label,Json.Arr{[Json.Str{place},Json.Arr{positions(args,path,source)}]}) <> sites,known}
    request : SourceQuery = SourceQuery{Build{suffix,mode,Compile.constraints(Compile.nonspace(tokens)),shapes,record(record_name,layout)},
      Arrays.rewrite(tokens,Compile.array_flags(shapes))}
    return Generate{request,next,session_key(mode,scope),bind,record_name,place,args},place)

def source_text(ctx: Context) -> String:
  match ctx:
    case Context{_,_,source,_,_,_,_,_}: source

def source_path(ctx: Context) -> String:
  match ctx:
    case Context{path,_,_,_,_,_,_,_}: path

def advance(+ctx: Context, +state: State) -> Step:
  match state:
    case State{Nil{},offset,_,pieces,code,sites,_}:
      Finished{Json.Arr{[Json.Str{String.join(List.reverse(&2,String,String.drop(source_text(ctx),offset) <> pieces),"")},
        Json.Str{String.join(List.reverse(&2,String,code),"\n")},Json.Obj{sites}]}}
    case State{block <> rest,_,_,_,_,_,_}: query(ctx,state,block,rest)

@unsafe
def substitute(kind: String, +record: String) -> String:
  match kind:
    case SNil{}: ""
    case SCon{+c,+tail}:
      Lex.select(String,String.starts_with(SCon{c,tail},"Record"), _ => record ++ substitute(String.drop(tail,5n),record),
        _ => SCon{c,substitute(tail,record)})

def insert(state: State, +scope: String, name: String, +record: String, generated: Emit.Code) -> State:
  State{blocks,offset,index,pieces,code,sites,+known} = state
  Emit.Code{source,+kind} = generated
  inferred = Text.choose(List<&2,Binding>,String.is_empty(scope),known,
    Binding{scope,name,Text.choose(String,String.is_empty(record),kind,substitute(kind,record))} <> known)
  State{blocks,offset,index,pieces,source <> code,sites,inferred}

def first_token(pair: String & Lex.Cursor) -> String:
  (token,_) = pair
  token

def parameter_number(source: String) -> Nat:
  match source:
    case SNil{}: 0n
    case SCon{+c,+tail}:
      +needle : String = "could not determine data type of parameter $"
      +text : String = SCon{c,tail}
      Lex.select(Nat,String.starts_with(text,needle),
        _ => Maybe.default(&2,Nat,Nat.read(first_token(Lex.token(Lex.Cursor{String.drop(text,String.length(needle)),0n},Lex.Identifier{}))),0n),
        _ => parameter_number(tail))

def diagnostic(+ctx: Context, arg: Maybe<&2,P.Parameter>, place: String, error: String) -> String:
  match arg:
    case None{}: place ++ ": " ++ error
    case Some{P.Parameter{expr,pos}}:
      SourceText.at(source_path(ctx),source_text(ctx),pos) ++ ": ${" ++ expr ++ "}: " ++ error ++ ". Add an explicit SQL cast."

def failed(ctx: Context, +error: String, place: String, args: List<&2,P.Parameter>) -> Step:
  +i = parameter_number(error)
  arg = Text.choose(Maybe<&2,P.Parameter>,Nat.is_eq(i,0n),None{},List.get(&2,P.Parameter,args,Nat.sub(i,1n)))
  Invalid{diagnostic(ctx,arg,place,error)}

def context(+input: Json.Json) -> Context:
  +syntax = Doc.text(Doc.get(input, "syntax"))
  Context{Doc.text(Doc.get(input,"path")),Doc.text(Doc.get(input,"name")),Doc.text(Doc.get(input,"source")),
    syntax, Declarations.functions(Lex.Cursor{syntax, 0n}, []),Doc.items(Doc.get(input,"sessions")),
    Doc.get(input,"controllers"),Doc.get(input,"records")}

def begin(scanned: P.Queries, +ctx: Context, imports: String) -> Step:
  match scanned:
    case P.Failure{offset,message}:
      Context{path,_,source,_,_,_,_,_} = ctx
      Invalid{SourceText.at(path,source,offset) ++ ": " ++ message}
    case P.Queries{blocks}:
      Context{_,+module,_,_,_,_,_,_} = ctx
      advance(ctx,State{blocks,0n,1n,["import ./" ++ module ++ ".bend as " ++ module ++ "\n"],[imports],[],[]})

def start(+ctx: Context, input: Json.Json) -> Step:
  Context{_,_,+source,_,_,_,_,_} = ctx
  begin(P.source_scan(source,Lex.Cursor{source,0n},[]),ctx,Doc.text(Doc.get(input,"imports")))
