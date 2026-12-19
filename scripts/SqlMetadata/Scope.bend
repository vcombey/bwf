import Base
import ../Tooling/Names.bend as Names
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json
import ../../libs/http/Text.bend as Text
import ../SqlSyntax/Declarations.bend as Declarations
import ./QueryCompile.bend as Compile

def first(parts: String & String) -> String:
  (a,_) = parts
  a

type Def is Data:
  Def{end: Nat, params: List<&2, Text.Field>}

def definition(items: List<&2, Declarations.Function>, +at: Nat) -> Def:
  match items:
    case Declarations.Function{start, end, _, _, params} <> rest:
      Lex.select(Def, Nat.is_lt(start, at), _ => Def{end, params}, _ => definition(rest, at))
    case _: Def{0n,[]}

def before_binding(source: String, +rev: String) -> String:
  match source:
    case SNil{}: ""
    case SCon{'<',SCon{'-',_}}: String.trim(String.reverse(rev))
    case SCon{'=',_}: String.trim(String.reverse(rev))
    case SCon{c,tail}: before_binding(tail,SCon{c,rev})

def local(pair: String & Lex.Cursor) -> Maybe<&2,Text.Field>:
  (+name,end) = pair
  +rest = String.trim_start(Lex.text(end))
  +kind = before_binding(String.drop(rest,1n),"")
  Text.choose(Maybe<&2,Text.Field>,Bool.not(String.is_empty(name) || String.is_empty(kind)) && String.starts_with(rest,":"),
    Some{Text.Field{name,kind}},None{})

def insert(value: Maybe<&2,Text.Field>, vars: List<&2,Text.Field>) -> List<&2,Text.Field>:
  match value:
    case None{}: vars
    case Some{item}: item <> vars

def compact(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{+c,+rest}: Lex.select(String,Char.is_space(c), _ => compact(rest), _ => SCon{c,compact(rest)})

# Resolve only declarations from the imported generated contract. A matching
# local type name or an unrelated module with an encode_ function is insufficient.
def adapter(parts: String & String, index: Json.Json) -> String:
  (+alias,member) = parts
  +fn = Doc.text(Doc.get(Doc.get(index,alias),member))
  Text.choose(String,String.is_empty(fn),"",alias ++ "." ++ fn)

def argument(+expr: String, vars: List<&2,Text.Field>, index: Json.Json, target: String) -> String:
  +kind = compact(Text.value_or(Text.lookup(vars,String.trim(expr)),""))
  +optional = String.starts_with(kind,"Maybe<&2,") && String.ends_with(kind,">")
  +inner = Text.choose(String,optional,String.take(String.drop(kind,9n),Nat.sub(String.length(kind),10n)),kind)
  +fn = adapter(Text.split_first(inner,'.'),index)
  Lex.select(String,String.is_empty(fn),_ => "(" ++ expr ++ ")",_ =>
    Text.choose(String,optional,"Maybe.map(&2, " ++ inner ++ ", " ++ target ++ ", " ++ fn ++ ", " ++ expr ++ ")",fn ++ "(" ++ expr ++ ")"))

def qualified_member(alias: String, +kind: String) -> String:
  Text.choose(String,Names.simple_identifier(kind) && Bool.not(Names.base_name(kind)),alias ++ "." ++ kind,kind)

def qualify(+alias: String, +kind: String) -> String:
  +tight = compact(kind)
  Lex.select(String,String.starts_with(tight,"Maybe<&2,") && String.ends_with(tight,">"),
    _ => "Maybe<&2," ++ qualified_member(alias,String.take(String.drop(tight,9n),Nat.sub(String.length(tight),10n))) ++ ">",
    _ => qualified_member(alias,kind))

def bind_fields(names: List<&2,String>, kinds: List<&2,Json.Json>, +alias: String) -> List<&2,Text.Field>:
  match names kinds:
    case name <> more Json.Str{kind} <> rest:
      +id = Declarations.binder(String.trim(name))
      +tail = bind_fields(more,rest,alias)
      Text.choose(List<&2,Text.Field>,Names.simple_identifier(id),
        Text.Field{id,qualify(alias,kind)} <> tail,tail)
    case _ _: []

def pattern_fields(parts: String & String, +alias: String, index: Json.Json) -> List<&2,Text.Field>:
  (ctor,+body) = parts
  +members = Doc.items(Doc.get(Doc.get(index,alias),"{" ++ ctor))
  Lex.select(List<&2,Text.Field>,String.ends_with(body,"}") && Bool.not(String.contains(body,"{")),
    _ => bind_fields(String.split(first(Text.split_first(body,'}')),','),members,alias),_ => [])

def destructure(parts: String & String, index: Json.Json) -> List<&2,Text.Field>:
  (+alias,pattern) = parts
  pattern_fields(Text.split_first(pattern,'{'),alias,index)

def assignment(parts: String & String, vars: List<&2,Text.Field>) -> Maybe<&2,Text.Field>:
  (left,right) = parts
  +name = String.trim(left)
  +value = String.trim(right)
  Text.choose(Maybe<&2,Text.Field>,Names.simple_identifier(name) && Names.simple_identifier(value),
    Some{Text.Field{name,Text.value_or(Text.lookup(vars,value),"")}},None{})

def locals(lines: List<&2,String>, +vars: List<&2,Text.Field>, +index: Json.Json) -> List<&2,Text.Field>:
  match lines:
    case Nil{}: vars
    case line <> tail:
      +trim = String.trim_start(line)
      +name = Declarations.binder(trim)
      +lhs = String.trim(first(Text.split_first(trim,'=')))
      fields = Lex.select(List<&2,Text.Field>,String.contains(lhs,"{") && String.contains(trim,"="),
        _ => destructure(Text.split_first(lhs,'.'),index),_ => [])
      +binding = local(Lex.token(Lex.Cursor{name,0n},Lex.Identifier{}))
      inferred = Lex.select(Maybe<&2,Text.Field>,String.contains(name,"="),
        _ => assignment(Text.split_first(name,'='),vars),_ => None{})
      locals(tail,insert(binding,insert(inferred,List.append(&2,Text.Field,fields,vars))),index)

def add_unique(vars: List<&2,Text.Field>, +seen: List<&2,String>) -> List<&2,Text.Field>:
  match vars:
    case Nil{}: []
    case Text.Field{+name,kind} <> +tail:
      Lex.select(List<&2,Text.Field>,List.contains(~String,~String.eq,seen,name), _ => add_unique(tail,seen),
        _ => Text.Field{name,kind} <> add_unique(tail,name <> seen))

def indent(+line: String) -> Nat:
  Nat.sub(String.length(line),String.length(String.trim_start(line)))

type Block is Data:
  Plain{}
  Session{key: String}
  Layout{key: String, action: String, page: String}
  Action{key: String, api: String, family: String, format: String}

def key(block: Block) -> String:
  match block:
    case Session{id}: id
    case Layout{id,_,_}: id
    case Action{id,_,_,_}: id
    case _: ""

def response(reply: String & String, api: String, key: String) -> Block:
  (+name,+index) = reply
  family = String.take(name,Nat.sub(String.length(name),8n))
  format = String.take(index,Nat.sub(String.length(index),1n))
  Text.choose(Block,String.ends_with(name,"Response"),Action{key,api,family,format},Plain{})

def task(action: String, +reply: String, types: List<&2,Json.Json>, +key: String) -> Block:
  +api = first(Text.split_first(reply,'.'))
  Lex.select(Block,String.ends_with(reply,".Error") && Doc.contains(types,reply),_ => Layout{key,action,api},
    _ => response(Text.split_first(String.drop(reply,1n+String.length(api)),'<'),api,key))

# A local erased type binding such as -R = Api.HomeResponse can name the
# task's early response. Only consider bindings in the surrounding block.
def local_type(+name: String, lines: List<&2,String>, +depth: Nat) -> String:
  match lines:
    case Nil{}: name
    case +line <> +rest:
      +level = indent(line)
      +text = compact(line)
      Lex.select(String,String.is_empty(text) || Nat.is_gt(level,depth), _ => local_type(name,rest,depth), _ =>
        Lex.select(String,Nat.is_eq(level,0n), _ => name, _ =>
          +prefix = "-" ++ name ++ "="
          Lex.select(String,String.starts_with(text,prefix), _ => String.drop(text,String.length(prefix)),
            _ => local_type(name,rest,level))))

def block(parts: String & String, +types: List<&2,Json.Json>, at: Nat, bound: Bool, lines: List<&2,String>, depth: Nat) -> Block:
  (+name, args) = parts
  +id = Nat.show(at)
  Lex.select(Block,Doc.contains(types,name) && String.ends_with(name,".Session"), _ => Session{id}, _ =>
    Lex.select(Block,bound && String.ends_with(name,".Task") && Doc.contains(types,name),
      _ => +reply = first(Text.split_first(args,','))
        resolved = Lex.select(String,String.contains(reply,"."), _ => reply, _ => local_type(reply,lines,depth))
        task(first(Text.split_first(name,'.')),resolved,types,id),_ => Plain{}))

def monad(text: String, boundary: Bool) -> String:
  match text:
    case SNil{}: ""
    case SCon{+c,+tail}:
      +s : String = SCon{c,tail}
      Lex.select(String,boundary && (String.starts_with(s,"do ") || String.starts_with(s,"do\t")),
        _ => compact(String.drop(s,2n)),
        _ => monad(tail,Bool.not(Lex.in_class(Lex.Qualified{},c))))

def header(+name: String, following: List<&2,String>) -> String:
  # A do block may wrap between the opening angle and the response type.
  Lex.select(String,String.contains(name,",") || Bool.not(String.contains(name,".Task")), _ => name,
    _ => name ++ compact(first(Text.split_first(String.join(following," "),','))))

def previous(lines: List<&2,String>, +offset: Nat, +depth: Nat, +types: List<&2,Json.Json>, +bound: Bool,
             +following: List<&2,String>) -> Block:
  match lines:
    case Nil{}: Plain{}
    case +line <> +rest:
      +at = Nat.sub(offset,Nat.add(String.length(line),1n))
      +name = monad(line,True{})
      Lex.select(Block,String.is_empty(String.trim(line)) || Nat.is_ge(indent(line),depth),
        _ => previous(rest,at,depth,types,bound,line <> following), _ =>
          Lex.select(Block,String.starts_with(line,"def ") || String.starts_with(line,"@unsafe def "), _ => Plain{}, _ =>
            Lex.select(Block,String.is_empty(name), _ => previous(rest,at,indent(line),types,bound,line <> following),
              _ => block(Text.split_first(header(name,following),'<'),types,at,bound,rest,indent(line)))))

def lines(reversed: List<&2,String>, at: Nat, types: List<&2,Json.Json>, bound: Bool) -> Block:
  match reversed:
    case +prefix <> rest: previous(rest,Nat.sub(at,String.length(prefix)),indent(prefix),types,bound,[])
    case _: Plain{}

def enclosing(syntax: String, +at: Nat, types: List<&2,Json.Json>, bound: Bool) -> Block:
  lines(List.reverse(&2,String,String.lines(String.take(syntax,at))),at,types,bound)

def nullable_value(text: String, boundary: Bool) -> Bool:
  match text:
    case SNil{}: False{}
    case SCon{+c,+rest}:
      +value : String = SCon{c,rest}
      (boundary && (String.starts_with(value,"Some{") || String.starts_with(value,"None{"))) ||
        nullable_value(rest,Bool.not(Lex.in_class(Lex.Identifier{},c)))

def uuid_parts(items: List<&2,String>) -> Bool:
  match items:
    case "Uuid" <> Nil{}: True{}
    case _ <> "Uuid" <> Nil{}: True{}
    case _: False{}

def literal_hint(+raw: String) -> String:
  +text = String.trim(raw)
  +tight = compact(text)
  Lex.select(String,String.starts_with(text,"Some{") || String.starts_with(text,"None{") ||
    (String.starts_with(text,"{") && String.contains(tight,":Maybe<")), _ => "Maybe<", _ =>
    Lex.select(String,String.starts_with(text,"["), _ => Text.choose(String,nullable_value(tight,True{}),"List<&2, Maybe<","List<"), _ =>
      Text.choose(String, String.contains(tight,"{") && uuid_parts(String.split(first(Text.split_first(tight,'{')),'.')),"Sql.Uuid","")))

def member(parts: String & String) -> String:
  (_,name) = parts
  first(Text.split_first(name,'>'))

def hint(+expression: String, vars: List<&2,Text.Field>) -> Compile.Hint:
  +kind = Text.value_or(Text.lookup(vars,String.trim(expression)),literal_hint(expression))
  +tight = compact(kind)
  Compile.Hint{String.starts_with(kind,"List<"), String.starts_with(kind,"Maybe<"),
    String.contains(tight,"List<Maybe<") || String.contains(tight,"List<&2,Maybe<"),
    String.is_empty(kind) || String.contains(kind,"Id<") || String.ends_with(tight,".UserId") ||
      (String.starts_with(tight,"Maybe<") && String.ends_with(tight,".UserId>")),
    String.eq(tight,"U32") || String.eq(tight,"Maybe<&2,U32>"), member(Text.split_first(tight,'.'))}
