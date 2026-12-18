import Base
import ./Catalog.bend as Catalog
import ./Tree.bend as Tree
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

type Visit is Data:
  Visit{query: Tree.Tree, node: Tree.Tree}

def accept(name: Maybe<&2, String>, index: Result<&2, &2, String, U32>) -> List<&2, Text.Field>:
  match name index:
    case Some{_} Done{0}: []
    case Some{label} Done{id}: [Text.Field{U32.show(U32.sub(id, 1)), label}]
    case _ _: []

# Follow expressions which select a value for the same column. A computed
# result such as journal_slug(title) does not give its argument the result type.
def branches(xs: List<&2,Tree.Tree>) -> List<&2,Tree.Tree>:
  match xs:
    case Nil{}: []
    case x <> rest: Tree.field(x,"result") <> branches(rest)

def values_at(rows: List<&2,Tree.Tree>, +column: String) -> List<&2,Tree.Tree>:
  match rows:
    case Nil{}: []
    case row <> rest: Tree.at(Tree.list(row),column) <> values_at(rest,column)

def alternatives(+value: Tree.Tree, kind: String) -> List<&2,Tree.Tree>:
  match kind:
    case "RELABELTYPE": [Tree.field(value,"arg")]
    case "COERCEVIAIO": [Tree.field(value,"arg")]
    case "COERCETODOMAIN": [Tree.field(value,"arg")]
    case "ARRAYCOERCEEXPR": [Tree.field(value,"arg")]
    case "FUNCEXPR":
      # PostgreSQL represents implicit and explicit casts as function calls.
      Text.choose(List<&2,Tree.Tree>,Tree.member(value,"funcformat","1") || Tree.member(value,"funcformat","2"),
        [Tree.at(Tree.child(value,"args"),"1")],[])
    case "COALESCEEXPR": Tree.child(value,"args")
    case "NULLIFEXPR": Tree.child(value,"args")
    case "CASEEXPR": Tree.field(value,"defresult") <> branches(Tree.child(value,"args"))
    case "ARRAYEXPR": Tree.child(value,"elements")
    case "MINMAXEXPR": Tree.child(value,"args")
    case _: []

def variable(+query: Tree.Tree, +value: Tree.Tree) -> Tree.Tree:
  Lex.select(Tree.Tree, Tree.tagged(value,"VAR") && Tree.member(value,"varlevelsup","0"),
    _ => Tree.at(Tree.child(query,"rtable"),Tree.string(value,"varno")), _ => Tree.Missing{})

def cte(entries: List<&2,Tree.Tree>, +name: String) -> Tree.Tree:
  match entries:
    case Nil{}: Tree.Missing{}
    case +entry <> rest:
      Lex.select(Tree.Tree,Tree.member(entry,"ctename",name) && Tree.member(entry,"cterecursive","false"),
        _ => Tree.field(entry,"ctequery"), _ => cte(rest,name))

def projection(query: Tree.Tree, +entry: Tree.Tree) -> Tree.Tree:
  Lex.select(Tree.Tree,Tree.member(entry,"ctelevelsup","0") && Tree.member(entry,"self_reference","false"),
    _ => cte(Tree.child(query,"cteList"),Tree.string(entry,"ctename")), _ => Tree.field(entry,"subquery"))

# Keep the owner query when following a projected parameter or a VALUES row.
@unsafe
def parameters(+column: Maybe<&2,String>, +query: Tree.Tree, +value: Tree.Tree) -> List<&2,Text.Field>:
  match column:
    case None{}: []
    case Some{name}: parameter_nodes(Some{name},query,value,Tree.kind(value))

@unsafe
def parameter_nodes(+column: Maybe<&2,String>, +query: Tree.Tree, +value: Tree.Tree, kind: String) -> List<&2,Text.Field>:
  match kind:
    case "PARAM":
      # PARAM_SUBLINK refers to a SELECT output, not a client placeholder.
      Lex.select(List<&2,Text.Field>,Tree.member(value,"paramkind","0"),
        _ => accept(column,Url.parse_u32(Tree.string(value,"paramid"))), _ => [])
    case "VAR":
      +entry = variable(query,value)
      +index = Tree.string(value,"varattno")
      +sub = projection(query,entry)
      Lex.select(List<&2,Text.Field>,Tree.present(sub),_ =>
        parameters(column,sub,Tree.field(Tree.at(Tree.targets(sub),index),"expr")),_ =>
        inputs(column,query,values_at(Tree.child(entry,"values_lists"),index)))
    case "SUBLINK":
      +sub = Tree.field(value,"subselect")
      Lex.select(List<&2,Text.Field>,List.contains(~String,~String.eq,["1","2","4"],Tree.string(value,"subLinkType")),_ =>
        parameters(column,sub,Tree.field(Tree.at(Tree.targets(sub),"1"),"expr")),_ => [])
    case _: inputs(column,query,alternatives(value,Tree.kind(value)))

@unsafe
def inputs(+column: Maybe<&2,String>, +query: Tree.Tree, xs: List<&2,Tree.Tree>) -> List<&2,Text.Field>:
  match xs:
    case Nil{}: []
    case x <> rest: List.append(&2,Text.Field,parameters(column,query,x),inputs(column,query,rest))

def origin(+catalog: Catalog.Catalog, +query: Tree.Tree, +value: Tree.Tree) -> Maybe<&2,String>:
  +entry = variable(query,value)
  +index = Tree.string(value,"varattno")
  +target = Tree.at(Tree.targets(projection(query,entry)),index)
  Lex.select(Maybe<&2,String>,Tree.member(entry,"rtekind","0"),
    _ => Catalog.nominal(catalog,Tree.string(entry,"relid"),index),
    _ => Catalog.nominal(catalog,Tree.string(target,"resorigtbl"),Tree.string(target,"resorigcol")))

@unsafe
def against(+catalog: Catalog.Catalog, +query: Tree.Tree, +value: Tree.Tree, expressions: List<&2,Tree.Tree>) -> List<&2,Text.Field>:
  match expressions:
    case Nil{}: []
    case +x <> +rest:
      Lex.select(List<&2,Text.Field>,Tree.tagged(x,"VAR"),
        _ => List.append(&2,Text.Field,parameters(origin(catalog,query,x),query,value),against(catalog,query,value,rest)),
        _ => against(catalog,query,value,List.append(&2,Tree.Tree,alternatives(x,Tree.kind(x)),rest)))

def operands(+catalog: Catalog.Catalog, +query: Tree.Tree, elements: List<&2, Tree.Tree>) -> List<&2, Text.Field>:
  match elements:
    case +first <> +second <> Nil{}:
      List.append(&2, Text.Field, against(catalog,query,second,[first]),against(catalog,query,first,[second]))
    case _: []

def targets(+catalog: Catalog.Catalog, +query: Tree.Tree, +relation: Tree.Tree, items: List<&2, Tree.Tree>) -> List<&2, Text.Field>:
  match items:
    case Nil{}: []
    case +target <> rest:
      column = Catalog.nominal(catalog,Tree.string(relation,"relid"),Tree.string(target,"resno"))
      List.append(&2, Text.Field, parameters(column,query,Tree.field(target,"expr")), targets(catalog,query,relation,rest))

def assignments(actions: List<&2,Tree.Tree>) -> List<&2,Tree.Tree>:
  match actions:
    case Nil{}: []
    case action <> rest: List.append(&2,Tree.Tree,Tree.child(action,"targetList"),assignments(rest))

def write_targets(+query: Tree.Tree) -> List<&2, Tree.Tree>:
  Tree.real_targets(List.concat(&2,Tree.Tree,[Tree.child(query,"targetList"),
      Tree.child(Tree.field(query,"onConflict"),"onConflictSet"),assignments(Tree.child(query,"mergeActionList"))]))

def mutation(catalog: Catalog.Catalog, +query: Tree.Tree, +relation: Tree.Tree) -> List<&2, Text.Field>:
  Lex.select(List<&2, Text.Field>, Tree.tagged(relation, "RANGETBLENTRY") && Tree.truth(relation, "relid"),
    _ => targets(catalog, query, relation, write_targets(query)), _ => [])

def assigns(+catalog: Catalog.Catalog, +owner: Tree.Tree, +item: Tree.Tree, name: String) -> List<&2, Text.Field>:
  match name:
    case "QUERY":
      Lex.select(List<&2, Text.Field>, Tree.member(item, "commandType", "2") || Tree.member(item, "commandType", "3") || Tree.member(item, "commandType", "5"),
        _ => mutation(catalog, item, Tree.at(Tree.child(item, "rtable"), Tree.string(item, "resultRelation"))), _ => [])
    case "SUBLINK":
      # IN (SELECT ...), ANY and ALL compare the left operand to a subquery.
      +test = Tree.field(item,"testexpr")
      Lex.select(List<&2,Text.Field>,Tree.tagged(test,"OPEXPR"), _ =>
        against(catalog,owner,item,[Tree.at(Tree.child(test,"args"),"1")]), _ => [])
    case "OPEXPR": operands(catalog, owner, Tree.child(item, "args"))
    case "SCALARARRAYOPEXPR": operands(catalog, owner, Tree.child(item, "args"))
    case "DISTINCTEXPR": operands(catalog, owner, Tree.child(item, "args"))
    case _: []

def push(+owner: Tree.Tree, children: List<&2, Tree.Tree>, rest: List<&2, Visit>) -> List<&2, Visit>:
  match children:
    case Nil{}: rest
    case item <> tail: Visit{owner, item} <> push(owner, tail, rest)

@unsafe
def visit(+catalog: Catalog.Catalog, jobs: List<&2, Visit>, hints: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match jobs:
    case Nil{}: hints
    case Visit{owner, Tree.Group{nodes}} <> rest: visit(catalog, push(owner, nodes, rest), hints)
    case Visit{+owner, Tree.Node{+name, +fields}} <> rest:
      +node : Tree.Tree = Tree.Node{name, fields}
      +scope = Text.choose(Tree.Tree, String.eq(name, "QUERY"), node, owner)
      visit(catalog, push(scope, Catalog.fields(fields), rest),
        List.append(&2, Text.Field, assigns(catalog, scope, node, name), hints))
    case _ <> rest: visit(catalog, rest, hints)

def entries(values: List<&2, Text.Field>, +conflicts: List<&2, String>) -> List<&2, Text.Field>:
  match values:
    case Nil{}: []
    case Text.Field{+index, +label} <> rest:
      +remaining = entries(rest, conflicts)
      Text.choose(List<&2, Text.Field>, Catalog.includes(conflicts, index),
        Text.choose(List<&2,Text.Field>,String.starts_with(label,"."),Text.Field{index,"!conflict"} <> remaining,remaining),
        Text.Field{index, label} <> remaining)

def collect(hints: List<&2, Text.Field>, +seen: List<&2, Text.Field>, +conflicts: List<&2, String>)
             -> List<&2, Text.Field>:
  match hints:
    case Nil{}: entries(seen, conflicts)
    case Text.Field{+index, +name} <> +rest:
      +known = Text.value_or(Text.lookup(seen, index), "")
      Lex.select(List<&2, Text.Field>, String.is_empty(known),
        _ => collect(rest, Text.Field{index, name} <> seen, conflicts),
        _ => collect(rest, seen, Text.choose(List<&2, String>, String.eq(known, name), conflicts, index <> conflicts)))

def infer(catalog: Catalog.Catalog, +root: Tree.Tree) -> List<&2, Text.Field>:
  collect(visit(catalog, [Visit{root, root}], []), [], [])
