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

def parameter(catalog: Catalog.Catalog, relation: Tree.Tree, column: String, value: Tree.Tree) -> List<&2, Text.Field>:
  accept(Catalog.nominal(catalog, Tree.string(relation, "relid"), column),
    Url.parse_u32(Tree.string(value, "paramid")))

def operand(+catalog: Catalog.Catalog, +query: Tree.Tree, +value: Tree.Tree, +variable: Tree.Tree) -> List<&2, Text.Field>:
  +relation = Tree.at(Tree.child(query, "rtable"), Tree.string(variable, "varno"))
  Lex.select(List<&2, Text.Field>, Tree.tagged(value, "PARAM") && Tree.tagged(variable, "VAR") &&
    Tree.member(variable, "varlevelsup", "0") && Tree.member(variable, "vartype", "2950") &&
    Tree.tagged(relation, "RANGETBLENTRY") && Tree.truth(relation, "relid"),
    _ => parameter(catalog, relation, Tree.string(variable, "varattno"), value), _ => [])

def operands(+catalog: Catalog.Catalog, +query: Tree.Tree, elements: List<&2, Tree.Tree>) -> List<&2, Text.Field>:
  match elements:
    case first <> second <> Nil{}:
      +left = Tree.without_relabel(first)
      +right = Tree.without_relabel(second)
      List.append(&2, Text.Field, operand(catalog, query, left, right), operand(catalog, query, right, left))
    case _: []

def projected_parameter(+query: Tree.Tree, +value: Tree.Tree) -> Tree.Tree:
  +index = Tree.string(value, "varattno")
  +source = Tree.at(Tree.child(query, "rtable"), Tree.string(value, "varno"))
  +target = Tree.at(Tree.targets(Tree.field(source, "subquery")), index)
  Lex.select(Tree.Tree, Tree.tagged(value, "VAR") && Tree.member(value, "varlevelsup", "0") &&
    Tree.member(source, "rtekind", "1") && Tree.member(target, "resno", index),
    _ => Tree.without_relabel(Tree.field(target, "expr")), _ => value)

def targets(+catalog: Catalog.Catalog, +query: Tree.Tree, +relation: Tree.Tree, items: List<&2, Tree.Tree>) -> List<&2, Text.Field>:
  match items:
    case Nil{}: []
    case +target <> rest:
      +value = projected_parameter(query, Tree.without_relabel(Tree.field(target, "expr")))
      +tail = targets(catalog, query, relation, rest)
      Lex.select(List<&2, Text.Field>, Tree.tagged(value, "PARAM") && Tree.member(value, "paramtype", "2950"),
        _ => List.append(&2, Text.Field, parameter(catalog, relation, Tree.string(target, "resno"), value), tail),
        _ => tail)

def mutation(catalog: Catalog.Catalog, +query: Tree.Tree, +relation: Tree.Tree) -> List<&2, Text.Field>:
  Lex.select(List<&2, Text.Field>, Tree.tagged(relation, "RANGETBLENTRY") && Tree.truth(relation, "relid"),
    _ => targets(catalog, query, relation, Tree.child(query, "targetList")), _ => [])

def assigns(+catalog: Catalog.Catalog, +owner: Tree.Tree, +item: Tree.Tree, name: String) -> List<&2, Text.Field>:
  match name:
    case "QUERY":
      Lex.select(List<&2, Text.Field>, Tree.member(item, "commandType", "2") || Tree.member(item, "commandType", "3"),
        _ => mutation(catalog, item, Tree.at(Tree.child(item, "rtable"), Tree.string(item, "resultRelation"))), _ => [])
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
    case Text.Field{+index, label} <> rest:
      +remaining = entries(rest, conflicts)
      Text.choose(List<&2, Text.Field>, Catalog.includes(conflicts, index),
        remaining, Text.Field{index, label} <> remaining)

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
