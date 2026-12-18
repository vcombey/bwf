import Base
import ./Catalog.bend as Catalog
import ./Keys.bend as Keys
import ./Infer.bend as Infer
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

type Context is Data:
  Context{params: List<&2, String>, catalog: Catalog.Catalog, scope: Infer.Scope}

# A single non-null alternative suffices for COALESCE. For CASE every
# result must be safe, including PostgreSQL's implicit ELSE NULL.
def combine(coalesce: Bool, left: Nullability, right: Nullability) -> Nullability:
  match coalesce left right:
    case True{} Required{} _: Required{}
    case True{} _ Required{}: Required{}
    case True{} Nullable{reason} Nullable{_}: Nullable{reason}
    case False{} Nullable{reason} _: Nullable{reason}
    case False{} _ Nullable{reason}: Nullable{reason}
    case False{} Required{} Required{}: Required{}
    case _ _ _: Unknown{}

@unsafe
def choices(+ctx: Context, items: List<&2, Tree.Tree>, +coalesce: Bool) -> Nullability:
  match items:
    case Nil{}: Text.choose(Nullability, coalesce, Nullable{"NULL"}, Required{})
    case head <> rest: combine(coalesce, expression(ctx, head), choices(ctx, rest, coalesce))

# A direct IS NOT NULL guard on the same variable narrows it in this
# SELECT/UPDATE. OR, negation and tests on a different alias do not.
@unsafe
def guarded(+value: Tree.Tree, conditions: List<&2, Tree.Tree>) -> Bool:
  match conditions:
    case Nil{}: False{}
    case +test <> +tail:
      Lex.select(Bool, Tree.tagged(test, "BOOLEXPR") && Tree.member(test, "boolop", "and"),
        _ => guarded(value, List.append(&2, Tree.Tree, Tree.child(test, "args"), tail)), _ =>
          +arg = Tree.without_relabel(Tree.field(test, "arg"))
          (Tree.tagged(test, "NULLTEST") && Tree.member(test, "nulltesttype", "1") &&
            Tree.tagged(arg, "VAR") && Tree.member(arg, "varlevelsup", "0") &&
            Tree.member(arg, "varno", Tree.string(value, "varno")) &&
            Tree.member(arg, "varattno", Tree.string(value, "varattno"))) || guarded(value, tail))

# Follow the output position, not the name. An INSERT may reorder its
# columns, and a VALUES range table has one expression per row.
@unsafe
def projected(+ctx: Context, source: Maybe<&2, Infer.Scope>, +relation: Tree.Tree, +index: String) -> Nullability:
  Context{params, catalog, _} = ctx
  match source:
    case Some{+scope}:
      +query = Infer.query(scope)
      Lex.select(Nullability, Tree.truth(query, "setOperations"), _ => Unknown{}, _ =>
        expression(Context{params, catalog, scope}, Tree.field(Tree.at(Tree.targets(query), index), "expr")))
    case None{}:
      Lex.select(Nullability, Tree.truth(relation, "values_lists"),
        _ => choices(ctx, Keys.values_at(Tree.child(relation, "values_lists"), index), False{}), _ => Unknown{})

@unsafe
def source_value(+ctx: Context, +value: Tree.Tree) -> Nullability:
  Context{_, catalog, +scope} = ctx
  +number = Tree.string(value, "varno")
  +relation = Keys.variable(Infer.query(scope), value)
  +index = Tree.string(value, "varattno")
  Lex.select(Nullability, Infer.source_nullable(scope, value, number), _ => Nullable{"outer join result"}, _ =>
    Lex.select(Nullability, Tree.member(relation, "rtekind", "0") &&
      Catalog.includes(["r", "p"], Tree.string(relation, "relkind")),
      _ => Text.choose(Nullability, Catalog.required_column(catalog, relation, index),
        Required{}, Nullable{"nullable source column"}),
      _ => projected(ctx, Infer.source_scope(scope, relation), relation, index)))

@unsafe
def variable(+ctx: Context, +value: Tree.Tree) -> Nullability:
  Context{_, _, scope} = ctx
  +condition = Tree.field(Tree.field(Infer.query(scope), "jointree"), "quals")
  Lex.select(Nullability, Tree.member(value, "varlevelsup", "0"), _ =>
    Lex.select(Nullability, guarded(value, [condition]), _ => Required{}, _ => source_value(ctx, value)), _ => Unknown{})

@unsafe
def classify(+ctx: Context, +value: Tree.Tree, kind: String) -> Nullability:
  Context{params, catalog, scope} = ctx
  match kind:
    case "VAR": variable(ctx, value)
    case "CONST": Text.choose(Nullability, Tree.member(value, "constisnull", "true"), Nullable{"NULL"}, Required{})
    case "PARAM":
      +id = Tree.string(value, "paramid")
      Text.choose(Nullability, Tree.member(value, "paramkind", "0") && Catalog.includes(params, id),
        Nullable{Compile.maybe_assignment() ++ id}, Required{})
    case "NULLIFEXPR": Nullable{"nullable NULLIF result"}
    case "COALESCEEXPR": choices(ctx, Tree.child(value, "args"), True{})
    case "CASEEXPR":
      choices(ctx, Tree.field(value, "defresult") <> Keys.branches(Tree.child(value, "args")), False{})
    case "COERCEVIAIO": expression(ctx, Tree.field(value, "arg"))
    case "ARRAYCOERCEEXPR": expression(ctx, Tree.field(value, "arg"))
    case "COERCETODOMAIN": expression(ctx, Tree.field(value, "arg"))
    case "FUNCEXPR":
      Lex.select(Nullability, Tree.member(value, "funcformat", "1") || Tree.member(value, "funcformat", "2"),
        _ => expression(ctx, Tree.at(Tree.child(value, "args"), "1")), _ => Unknown{})
    case _:
      Text.choose(Nullability, Infer.nonnull(catalog, Infer.Expression{scope, value}), Required{}, Unknown{})

@unsafe
def expression(ctx: Context, raw: Tree.Tree) -> Nullability:
  +value = Tree.without_relabel(raw)
  classify(ctx, value, Tree.kind(value))

def problem(value: Nullability, relation: Tree.Tree, target: Tree.Tree) -> Maybe<&2, String>:
  match value:
    case Nullable{reason}:
      name = Tree.string(Tree.field(relation, "eref"), "aliasname") ++ "." ++ Tree.string(target, "resname")
      Some{"Cannot assign " ++ reason ++ " to NOT NULL column " ++ name ++ ". Supply a non-null value or use COALESCE."}
    case _: None{}

def targets(+ctx: Context, +relation: Tree.Tree,
            items: List<&2, Tree.Tree>) -> Maybe<&2, String>:
  Context{_, catalog, _} = ctx
  match items:
    case Nil{}: None{}
    case +target <> rest:
      issue = Lex.select(Maybe<&2, String>, Catalog.required_column(catalog, relation, Tree.string(target, "resno")),
        _ => problem(expression(ctx, Tree.field(target, "expr")), relation, target), _ => None{})
      Maybe.or(&2, String, issue, targets(ctx, relation, rest))

# Data-modifying CTEs have their own range tables and resultRelation.
@unsafe
def check(+params: List<&2, String>, +catalog: Catalog.Catalog, +query: Tree.Tree) -> Maybe<&2, String>:
  +relation = Tree.at(Tree.child(query, "rtable"), Tree.string(query, "resultRelation"))
  issue = Lex.select(Maybe<&2, String>, Catalog.includes(["2", "3", "5"], Tree.string(query, "commandType")),
    _ => targets(Context{params, catalog, Infer.Scope{query, []}}, relation, Keys.write_targets(query)), _ => None{})
  Maybe.or(&2, String, issue, ctes(params, catalog, Tree.child(query, "cteList")))

@unsafe
def ctes(+params: List<&2, String>, +catalog: Catalog.Catalog, entries: List<&2, Tree.Tree>) -> Maybe<&2, String>:
  match entries:
    case Nil{}: None{}
    case entry <> rest:
      Maybe.or(&2, String, check(params, catalog, Tree.field(entry, "ctequery")), ctes(params, catalog, rest))
