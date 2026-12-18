import Base
import ./Catalog.bend as Catalog
import ./Keys.bend as Keys
import ./Infer.bend as Infer
import ./Tree.bend as Tree
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

# Follow value-preserving expressions only. Constants, unbound columns and
# calls to application functions carry no known column identity.
def Names() -> Type:
  List<&2, String>

def known(name: Maybe<&2, String>) -> Names:
  match name:
    case None{}: []
    case Some{label}: [label]

@unsafe
def branch(+db: Catalog.Catalog, +scope: Infer.Scope, +op: Tree.Tree, +pos: String) -> Names:
  Lex.select(Names, Tree.tagged(op, "SETOPERATIONSTMT"), _ =>
    List.append(&2, String, branch(db, scope, Tree.field(op, "larg"), pos),
      branch(db, scope, Tree.field(op, "rarg"), pos)), _ =>
    +entry = Tree.at(Tree.child(Infer.query(scope), "rtable"), Tree.string(op, "rtindex"))
    output(db, Infer.source_scope(scope, entry), pos))

@unsafe
def output(+db: Catalog.Catalog, source: Maybe<&2, Infer.Scope>, +pos: String) -> Names:
  match source:
    case None{}: []
    case Some{+scope}:
      +query = Infer.query(scope)
      +op = Tree.field(query, "setOperations")
      Lex.select(Names, Tree.present(op), _ => branch(db, scope, op, pos),
        _ => origins(db, scope, [Tree.field(Tree.at(Tree.targets(query), pos), "expr")]))

@unsafe
def column(+db: Catalog.Catalog, owner: Maybe<&2, Infer.Scope>, +value: Tree.Tree) -> Names:
  match owner:
    case None{}: []
    case Some{+scope}:
      +entry = Tree.at(Tree.child(Infer.query(scope), "rtable"), Tree.string(value, "varno"))
      +pos = Tree.string(value, "varattno")
      Lex.select(Names, Tree.member(entry, "rtekind", "0"),
        _ => known(Catalog.nominal(db, Tree.string(entry, "relid"), pos)), _ =>
        Lex.select(Names, Tree.truth(entry, "values_lists"),
          _ => origins(db, scope, Keys.values_at(Tree.child(entry, "values_lists"), pos)),
          _ => output(db, Infer.source_scope(scope, entry), pos)))

@unsafe
def origin(+db: Catalog.Catalog, +scope: Infer.Scope, +x: Tree.Tree, +kind: String) -> Names:
  match kind:
    case "VAR": column(db, Infer.owner(scope, Url.parse_u32(Tree.string(x, "varlevelsup"))), x)
    case "SUBLINK":
      Lex.select(Names, Tree.member(x, "subLinkType", "4"),
        _ => output(db, Infer.make_scope(scope, Tree.field(x, "subselect")), "1"), _ => [])
    case _: origins(db, scope, Keys.alternatives(x, kind))

@unsafe
def origins(+db: Catalog.Catalog, +scope: Infer.Scope, values: List<&2, Tree.Tree>) -> Names:
  match values:
    case Nil{}: []
    case +x <> rest: List.append(&2, String, origin(db, scope, x, Tree.kind(x)), origins(db, scope, rest))

def mismatch(names: Names) -> Maybe<&2, String>:
  match names:
    case +a <> +b <> rest:
      Text.choose(Maybe<&2, String>, String.eq(a, b), mismatch(b <> rest),
        Some{"Incompatible SQL column identities " ++ a ++ " and " ++ b})
    case _: None{}

def targets(+db: Catalog.Catalog, +scope: Infer.Scope, +relation: Tree.Tree, items: List<&2, Tree.Tree>) -> Maybe<&2, String>:
  match items:
    case Nil{}: None{}
    case +target <> rest:
      +pos = Tree.string(target, "resno")
      names = Lex.select(Names, Tree.truth(Infer.query(scope), "setOperations"),
        _ => output(db, Some{scope}, pos), _ =>
        List.append(&2, String, known(Catalog.nominal(db, Tree.string(relation, "relid"), pos)),
          origins(db, scope, [Tree.field(target, "expr")])))
      Maybe.or(&2, String, mismatch(names), targets(db, scope, relation, rest))

def comparison(+db: Catalog.Catalog, +node: Tree.Tree) -> Bool:
  +oid = Tree.string(node, "opno")
  Catalog.is_equality(db, oid) || Catalog.is_equality(db, "<>" ++ oid)

def check_node(+db: Catalog.Catalog, +scope: Infer.Scope, +x: Tree.Tree, +kind: String) -> Maybe<&2, String>:
  match kind:
    case "QUERY":
      Lex.select(Maybe<&2, String>, Tree.truth(x, "setOperations") || Catalog.includes(["2","3","5"], Tree.string(x, "commandType")),
        _ => targets(db, scope, Tree.at(Tree.child(x, "rtable"), Tree.string(x, "resultRelation")), Keys.write_targets(x)), _ => None{})
    case "SUBLINK":
      +test = Tree.field(x, "testexpr")
      Lex.select(Maybe<&2, String>, Tree.tagged(test, "OPEXPR") && comparison(db, test), _ =>
        mismatch(List.append(&2, String, origins(db, scope, Tree.child(test, "args")),
          output(db, Infer.make_scope(scope, Tree.field(x, "subselect")), "1"))), _ => None{})
    case _:
      Lex.select(Maybe<&2, String>, Catalog.includes(["OPEXPR","SCALARARRAYOPEXPR","DISTINCTEXPR"], kind),
        _ => Lex.select(Maybe<&2, String>, comparison(db, x),
          _ => mismatch(origins(db, scope, Tree.child(x, "args"))), _ => None{}),
        _ => Lex.select(Maybe<&2, String>, Catalog.includes(["CASEEXPR","COALESCEEXPR","NULLIFEXPR","MINMAXEXPR"], kind),
          _ => mismatch(origin(db, scope, x, kind)), _ => None{}))

@unsafe
def visit(+db: Catalog.Catalog, +owner: Infer.Scope, nodes: List<&2, Tree.Tree>) -> Maybe<&2, String>:
  match nodes:
    case Nil{}: None{}
    case Tree.Group{items} <> rest: visit(db, owner, List.append(&2, Tree.Tree, items, rest))
    case Tree.Node{+kind, +fields} <> rest:
      +node : Tree.Tree = Tree.Node{kind, fields}
      +scope = Text.choose(Infer.Scope, String.eq(kind, "QUERY"), Infer.into(owner, node), owner)
      Maybe.or(&2, String, check_node(db, scope, node, kind),
        Maybe.or(&2, String, visit(db, scope, Catalog.fields(fields)), visit(db, owner, rest)))
    case _ <> rest: visit(db, owner, rest)

def check(db: Catalog.Catalog, query: Tree.Tree) -> Maybe<&2, String>:
  visit(db, Infer.Scope{Tree.Missing{}, []}, [query])
