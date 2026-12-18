import Base
import ../Tooling/SourceText.bend as SourceText
import ./Emit.bend as Emit
import ./Scope.bend as Scope
import ./QueryCompile.bend as Compile
import ./Projection.bend as Projection
import ./Arrays.bend as Arrays
import ../SqlSyntax/Declarations.bend as Declarations
import ../SqlSyntax/Parser.bend as P
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Build is Data:
  Build{suffix: String, execution: Emit.Execution, is_constraints: Bool, hints: List<&2, Compile.Hint>,
        record: Maybe<&2, Compile.Record>, shared: Json.Json}

type SourceQuery is Data:
  SourceQuery{build: Build, sql: String}

type Context is Data:
  Context{path: String, name: String, source: String, syntax: String, definitions: List<&2, Declarations.Function>,
          types: List<&2,Json.Json>, records: Json.Json, adapters: Json.Json}

type Binding is Data:
  Binding{session: String, name: String, kind: String}

type State is Data:
  State{blocks: List<&2,P.Query>, offset: Nat, index: Nat, pieces: List<&2,String>, definitions: List<&2,String>,
        locations: List<&2,Sigma<&2,&2,String,_ => Json.Json>>, inferred: List<&2,Binding>}

type Call is Data:
  Call{block: Scope.Block, mode: Emit.Execution, name: String, record: String, suffix: String,
       kind: String, before: String, query: String, padding: String}

type Step is Data:
  Finished{output: Json.Json}
  Invalid{message: String}
  Generate{query: SourceQuery, next: State, call: Call, at: String, args: List<&2,P.Parameter>}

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

def expressions(args: List<&2,P.Parameter>, +vars: List<&2,Text.Field>, +index: Json.Json, +prefix: String, +i: U32) -> List<&2,String>:
  match args:
    case Nil{}: []
    case P.Parameter{expr,_} <> rest: Scope.argument(expr,vars,index,prefix ++ U32.show(i)) <> expressions(rest,vars,index,prefix,U32.add(i,1))

def positions(args: List<&2,P.Parameter>, +path: String, +source: String) -> List<&2,Json.Json>:
  match args:
    case Nil{}: []
    case P.Parameter{_,pos} <> rest: Json.Str{SourceText.at(path,source,pos)} <> positions(rest,path,source)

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

def lift(block: Scope.Block, kind: String, query: String, required: Bool) -> String:
  match block:
    case Scope.Layout{_,action,+page}:
      action ++ ".attempt(" ++ page ++ ".Error, " ++ kind ++ ", " ++ query ++ ", " ++ page ++ ".Internal{})"
    case Scope.Action{_,api,family,+format}:
      api ++ Text.choose(String,required,".require_",".attempt_") ++ family ++ "(" ++
        Text.choose(String,String.is_empty(format),"",format ++ ", ") ++ kind ++ ", " ++ query ++ ")"
    case _: query

def exec_mode(form: P.Form, db: String, block: Scope.Block) -> Emit.Execution:
  match form db block:
    case P.Statement{} _ _: Emit.Statement{}
    case _ SNil{} Scope.Session{_}: Emit.Session{}
    case _ SNil{} _: Emit.Application{}
    case _ _ _: Emit.Database{}

type Row is Data:
  Row{constructor: String, fields: List<&2,Json.Json>}

def row(name: String, value: Json.Json) -> Result<&2,&2,String,Maybe<&2,Row>>:
  match name value:
    case SNil{} _: Done{None{}}
    case _ Json.Str{message}: Fail{message}
    case _ Json.Arr{Json.Str{ctor} <> Json.Arr{fields} <> Nil{}}: Done{Some{Row{ctor,fields}}}
    case _ _: Fail{"Unknown SQL record " ++ name}

def record(name: String, r: Maybe<&2,Row>) -> Maybe<&2,Compile.Record>:
  match r:
    case None{}: None{}
    case Some{Row{_,+fields}}: Some{Compile.Record{name,Projection.paths(fields),Projection.conversions(fields)}}

def captures(name: String, r: Maybe<&2,Row>) -> List<&2,String>:
  match r:
    case None{}: []
    case Some{Row{ctor,fields}}: Projection.captures(name,ctor,fields)

def possible(value: Result<&2,&2,String,Step>, context: String) -> Step:
  match value:
    case Done{step}: step
    case Fail{error}: Invalid{context ++ ": " ++ error}

def context_vars(definition: Scope.Def, syntax: String, start: Nat, known: List<&2,Text.Field>, adapters: Json.Json) -> List<&2,Text.Field>:
  Scope.Def{end,scope} = definition
  Scope.add_unique(Scope.locals(String.lines(between(syntax,end,start)),List.append(&2,Text.Field,known,scope),adapters),[])

def query(context: Context, state: State, block: P.Query, rest: List<&2,P.Query>) -> Step:
  Context{+path,+module,+source,+syntax,defs,types,records,+adapters} = context
  State{_,previous,+index,pieces,code,sites,+known} = state
  P.Query{+start,+end,P.Body{+tokens,+args,_},+db,+form,+record_name} = block
  +bind = P.bound_name(form)
  +place = SourceText.at(path,source,start)
  +bound = Bool.not(String.is_empty(bind))
  +enclosing = Scope.enclosing(syntax,start,types,bound)
  +scope = Scope.key(enclosing)
  +mode = exec_mode(form,db,enclosing)
  +parameters = context_vars(Scope.definition(defs,start),syntax,start,fields(known,scope),adapters)
  +suffix = Nat.show(index)
  +label = module ++ ".query_" ++ suffix
  +shapes = hints(args,parameters)
  +kind = module ++ ".result_" ++ suffix ++ Text.choose(String,String.is_empty(record_name),"","(~" ++ record_name ++ ")")
  +prefix = between(source,previous,start)
  before = Lex.select(String,bound,_ => before_arrow(prefix) ++ " : " ++ kind ++ " <- ",_ => prefix)
  possible(do Result<&2,&2,String,Step>:
    +layout : Maybe<&2,Row> <- row(record_name,Doc.get(records,record_name))
    +inputs : List<&2,String> = List.append(&2,String,captures(record_name,layout),
      List.append(&2,String,Text.choose(List<&2,String>,String.is_empty(db),[],[db]),expressions(args,parameters,adapters,module ++ ".type_encode_" ++ suffix ++ "_",0)))
    +replacement : String = label ++ "(" ++ String.join(inputs,", ") ++ ")"
    padding : String = String.repeat("\n",Nat.sub(newline_count(between(source,start,end)),newline_count(replacement)))
    call : Call = Call{enclosing,mode,bind,record_name,suffix,kind,before,replacement,padding}
    next : State = State{rest,end,Nat.add(index,1n),pieces,code,
      (label,Json.Arr{[Json.Str{place},Json.Arr{positions(args,path,source)}]}) <> sites,known}
    request : SourceQuery = SourceQuery{Build{suffix,mode,Compile.constraints(Compile.nonspace(tokens)),shapes,record(record_name,layout),Doc.get(adapters,"$shared")},
      Arrays.rewrite(tokens,Compile.array_flags(shapes))}
    return Generate{request,next,call,place,args},place)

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

def binding_scope(block: Scope.Block, mode: Emit.Execution) -> String:
  match block mode:
    case Scope.Session{id} Emit.Session{}: id
    case Scope.Session{_} _: ""
    case +other _: Scope.key(other)

def requires_row(block: Scope.Block, row: String) -> Bool:
  match block:
    case Scope.Action{_,_,_,_}: Bool.not(String.is_empty(row))
    case _: False{}

def insert(state: State, call: Call, generated: Emit.Code) -> State:
  State{blocks,offset,index,pieces,code,sites,+known} = state
  Call{+block,+mode,+name,+record,suffix,result,before,query,padding} = call
  Emit.Code{source,value,+row} = generated
  +required = requires_row(block,row)
  +kind = Text.choose(String,required,row,value)
  +scope = binding_scope(block,mode)
  +raw = String.is_empty(scope)
  header = Emit.result_declaration(mode,suffix,record,kind,Bool.not(raw))
  piece = before ++ lift(block,result,query,required) ++ padding
  inferred = Text.choose(List<&2,Binding>,raw || String.is_empty(name),known,
    Binding{scope,name,Text.choose(String,String.is_empty(record),kind,substitute(kind,record))} <> known)
  State{blocks,offset,index,piece <> pieces,(header ++ source) <> code,sites,inferred}

def first_token(pair: String & Lex.Cursor) -> String:
  (token,_) = pair
  token

def parameter_number(source: String, +needle: String) -> Nat:
  match source:
    case SNil{}: 0n
    case SCon{+c,+tail}:
      +text : String = SCon{c,tail}
      Lex.select(Nat,String.starts_with(text,needle),
        _ => Maybe.default(&2,Nat,Nat.read(first_token(Lex.token(Lex.Cursor{String.drop(text,String.length(needle)),0n},Lex.Identifier{}))),0n),
        _ => parameter_number(tail,needle))

def diagnostic(+ctx: Context, arg: Maybe<&2,P.Parameter>, place: String, error: String, cast: Bool) -> String:
  match arg:
    case None{}: place ++ ": " ++ error
    case Some{P.Parameter{expr,pos}}:
      SourceText.at(source_path(ctx),source_text(ctx),pos) ++ ": ${" ++ expr ++ "}: " ++ error ++
        Text.choose(String,cast,". Add an explicit SQL cast.","")

def failed(ctx: Context, +error: String, place: String, args: List<&2,P.Parameter>) -> Step:
  +write = String.starts_with(error,"Cannot assign " ++ Compile.maybe_assignment())
  +i = parameter_number(error, Text.choose(String,write,Compile.maybe_assignment(),"could not determine data type of parameter $"))
  arg = Text.choose(Maybe<&2,P.Parameter>,Nat.is_eq(i,0n),None{},List.get(&2,P.Parameter,args,Nat.sub(i,1n)))
  Invalid{diagnostic(ctx,arg,place,error,Bool.not(write))}

def context(+input: Json.Json) -> Context:
  +syntax = Doc.text(Doc.get(input, "syntax"))
  Context{Doc.text(Doc.get(input,"path")),Doc.text(Doc.get(input,"name")),Doc.text(Doc.get(input,"source")),
    Declarations.mask(Lex.Cursor{syntax,0n}), Declarations.functions(Lex.Cursor{syntax, 0n}, []),Doc.items(Doc.get(input,"sessions")),
    Doc.get(input,"records"),Doc.get(input,"parameters")}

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
