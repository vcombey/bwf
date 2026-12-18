import Base
import ./Catalog.bend as Catalog
import ./Keys.bend as Keys
import ./QueryCompile.bend as Compile
import ./Tree.bend as Tree
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

# A missing proof of non-nullability (e.g. a user function) isn't evidence
# of a nullable argument. Leave unknown expressions to PostgreSQL.
type Nullability is Data:
  Required{}
  Nullable{reason: String}
  Unknown{}

def optional_parameters(items: List<&2, Compile.Hint>, +index: U32) -> List<&2, String>:
  match items:
    case Nil{}: []
    case Compile.Hint{_, optional, _, _, _, _} <> rest:
      +tail = optional_parameters(rest, U32.add(index, 1))
      Text.choose(List<&2, String>, optional, U32.show(index) <> tail, tail)

def classify(params: List<&2, String>, +value: Tree.Tree, kind: String) -> Nullability:
  match kind:
    case "CONST": Text.choose(Nullability, Tree.member(value, "constisnull", "true"), Nullable{"NULL"}, Required{})
    case "PARAM":
      +id = Tree.string(value, "paramid")
      Text.choose(Nullability, Tree.member(value, "paramkind", "0") && Catalog.includes(params, id),
        Nullable{"Maybe parameter $" ++ id}, Required{})
    case _: Unknown{}

def expression(params: List<&2, String>, raw: Tree.Tree) -> Nullability:
  +value = Tree.without_relabel(raw)
  classify(params, value, Tree.kind(value))

def problem(value: Nullability, relation: Tree.Tree, target: Tree.Tree) -> Maybe<&2, String>:
  match value:
    case Nullable{reason}:
      name = Tree.string(Tree.field(relation, "eref"), "aliasname") ++ "." ++ Tree.string(target, "resname")
      Some{"Cannot assign " ++ reason ++ " to NOT NULL column " ++ name ++ ". Supply a non-null value or use COALESCE."}
    case _: None{}

def targets(+catalog: Catalog.Catalog, +params: List<&2, String>, +relation: Tree.Tree,
            items: List<&2, Tree.Tree>) -> Maybe<&2, String>:
  match items:
    case Nil{}: None{}
    case +target <> rest:
      issue = Lex.select(Maybe<&2, String>, Catalog.required_column(catalog, relation, Tree.string(target, "resno")),
        _ => problem(expression(params, Tree.field(target, "expr")), relation, target), _ => None{})
      Maybe.or(&2, String, issue, targets(catalog, params, relation, rest))

# Data-modifying CTEs have their own range tables and resultRelation.
@unsafe
def check(+params: List<&2, String>, +catalog: Catalog.Catalog, +query: Tree.Tree) -> Maybe<&2, String>:
  +relation = Tree.at(Tree.child(query, "rtable"), Tree.string(query, "resultRelation"))
  issue = Lex.select(Maybe<&2, String>, Catalog.includes(["2", "3", "5"], Tree.string(query, "commandType")),
    _ => targets(catalog, params, relation, Keys.write_targets(query)), _ => None{})
  Maybe.or(&2, String, issue, ctes(params, catalog, Tree.child(query, "cteList")))

@unsafe
def ctes(+params: List<&2, String>, +catalog: Catalog.Catalog, entries: List<&2, Tree.Tree>) -> Maybe<&2, String>:
  match entries:
    case Nil{}: None{}
    case entry <> rest:
      Maybe.or(&2, String, check(params, catalog, Tree.field(entry, "ctequery")), ctes(params, catalog, rest))
