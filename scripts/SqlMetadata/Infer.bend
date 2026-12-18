import Base
import ../Tooling/Document.bend as Doc
import ../../libs/json/Json.bend as Json
import ./Catalog.bend as Catalog
import ./Keys.bend as Keys
import ./Tree.bend as Tree
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Lists.bend as Lists
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

type Scope is Data:
  Scope{query: Tree.Tree, parents: List<&2, Tree.Tree>}

type Test is Data:
  Known{result: Bool}
  Coalesced{scope: Scope, arguments: List<&2, Tree.Tree>}
  Conditional{scope: Scope, fallback: Tree.Tree, branches: List<&2, Tree.Tree>}
  EachCase{scope: Scope, branches: List<&2, Tree.Tree>}
  EachValue{scope: Scope, index: String, rows: List<&2, Tree.Tree>}
  Expression{scope: Scope, value: Tree.Tree}
  Column{scope: Scope, position: String}
  SetBranch{scope: Scope, operation: Tree.Tree, position: String}

type Bound is Data:
  Unknown{}
  ZeroBound{}
  OneBound{}
  LargerBound{}

def query(scope: Scope) -> Tree.Tree:
  match scope:
    case Scope{query, _}: query

def into(scope: Scope, source: Tree.Tree) -> Scope:
  match scope:
    case Scope{parent, scopes}: Scope{source, parent <> scopes}

def scope_at(stack: List<&2, Tree.Tree>, depth: Nat) -> Maybe<&2, Scope>:
  match stack depth:
    case current <> parents 0n: Some{Scope{current, parents}}
    case _ <> parents 1n+n: scope_at(parents, n)
    case Nil{} _: None{}

def owner(scope: Scope, parsed: Result<&2, &2, String, U32>) -> Maybe<&2, Scope>:
  match scope parsed:
    case Scope{current, parents} Done{depth}: scope_at(current <> parents, U32.to_nat(depth))
    case _ _: None{}

def matching_cte(name: String, +entry: Tree.Tree) -> Bool:
  Tree.member(entry, "ctename", name) && Tree.member(entry, "cterecursive", "false")

def make_scope(current: Scope, +source: Tree.Tree) -> Maybe<&2, Scope>:
  Text.choose(Maybe<&2, Scope>, Tree.tagged(source, "QUERY"), Some{into(current, source)}, None{})

def cte_scope(+current: Scope, cte: Maybe<&2, Tree.Tree>) -> Maybe<&2, Scope>:
  match cte:
    case None{}: None{}
    case Some{entry}: make_scope(current, Tree.field(entry, "ctequery"))

def search_cte(found: Maybe<&2, Scope>, name: String) -> Maybe<&2, Scope>:
  match found:
    case None{}: None{}
    case Some{+current}: cte_scope(current,
      Lists.find(~String, ~Tree.Tree, ~(id => entry => matching_cte(id, entry)), Tree.child(query(current), "cteList"), name))

def source_scope(+current: Scope, +relation: Tree.Tree) -> Maybe<&2, Scope>:
  +source = Tree.field(relation, "subquery")
  Text.choose(Maybe<&2, Scope>, Tree.tagged(source, "QUERY"), Some{into(current, source)},
    Text.choose(Maybe<&2, Scope>, Tree.member(relation, "self_reference", "false"),
      search_cte(owner(current, Url.parse_u32(Tree.string(relation, "ctelevelsup"))),
        Tree.string(relation, "ctename")), None{}))

def byte_magnitude(parsed: Result<&2, &2, String, U32>) -> U32:
  match parsed:
    case Done{value}: value
    case Fail{_}: 0

def octet(text: String) -> U32:
  match text:
    case SCon{'-', rest}: U32.mod(U32.sub(0, byte_magnitude(Url.parse_u32(rest))), 256)
    case _: U32.mod(byte_magnitude(Url.parse_u32(text)), 256)

def zero_byte(byte: Tree.Tree) -> Bool:
  U32.is_eq(octet(Tree.atom(byte)), 0)

def unsigned_high_byte(last: Maybe<&2, Tree.Tree>) -> Bool:
  match last:
    case None{}: False{}
    case Some{high}: U32.is_lt(octet(Tree.atom(high)), 128)

def bytes_bound(bytes: List<&2, Tree.Tree>) -> Bound:
  match bytes:
    case Nil{}: Unknown{}
    case +head <> +tail:
      +all_zero = List.all(~&2, ~Tree.Tree, ~zero_byte, tail)
      Text.choose(Bound, unsigned_high_byte(List.last(&2, Tree.Tree, head <> tail)),
        Text.choose(Bound, all_zero && zero_byte(head), ZeroBound{},
          Text.choose(Bound, all_zero && U32.is_eq(octet(Tree.atom(head)), 1), OneBound{}, LargerBound{})),
        Unknown{})

def number_width(kind: String) -> Nat:
  match kind:
    case "21": 2n
    case "23": 4n
    case "20": 8n
    case _: 0n

def typed_bound(+data: List<&2, Tree.Tree>, +width: Nat) -> Bound:
  Text.choose(Bound, Nat.is_eq(width, 0n) || Nat.is_lt(List.length(&2, Tree.Tree, data), width),
    Unknown{}, bytes_bound(List.take(&2, Tree.Tree, data, width)))

def integer_const(+node: Tree.Tree) -> Bound:
  Text.choose(Bound, Tree.tagged(node, "CONST") && Tree.member(node, "constisnull", "false") &&
    Tree.member(node, "constbyval", "true"),
    typed_bound(Tree.child(node, "constbytes"), number_width(Tree.string(node, "consttype"))), Unknown{})

def singleton(items: List<&2, Tree.Tree>, fallback: Tree.Tree) -> Tree.Tree:
  match items:
    case item <> Nil{}: item
    case _: fallback

def bound(catalog: Catalog.Catalog, +expression: Tree.Tree) -> Bound:
  integer_const(Text.choose(Tree.Tree, Tree.tagged(expression, "FUNCEXPR") &&
    Tree.member(expression, "funcresulttype", "20") &&
    Catalog.is_cast(catalog, Tree.string(expression, "funcid")),
    singleton(Tree.child(expression, "args"), expression), expression))

def known(value: Bound) -> Bool:
  match value:
    case Unknown{}: False{}
    case _: True{}

def zero(value: Bound) -> Bool:
  match value:
    case ZeroBound{}: True{}
    case _: False{}

def at_most_one(value: Bound) -> Bool:
  match value:
    case ZeroBound{}: True{}
    case OneBound{}: True{}
    case _: False{}

@unsafe
def join_nullable(+source: Tree.Tree, +index: String, +inherited: Bool) -> Bool:
  Lex.select(Bool, Tree.tagged(source, "RANGETBLREF"),
    _ => inherited && Tree.member(source, "rtindex", index),
    _ => Lex.select(Bool, Tree.tagged(source, "JOINEXPR"), _ =>
      (inherited && Tree.member(source, "rtindex", index)) ||
      join_nullable(Tree.field(source, "larg"), index, inherited ||
        Bool.not(Tree.member(source, "jointype", "0") || Tree.member(source, "jointype", "1"))) ||
      join_nullable(Tree.field(source, "rarg"), index, inherited ||
        Bool.not(Tree.member(source, "jointype", "0") || Tree.member(source, "jointype", "3"))),
      _ => False{}))

def explicit_nulling(marker: Tree.Tree) -> Bool:
  match marker:
    case Tree.Group{Tree.Atom{"b"} <> Nil{}}: False{}
    case _: Tree.present(marker)

def source_member(index: String, node: Tree.Tree) -> Bool:
  join_nullable(node, index, False{})

def source_nullable(+scope: Scope, +value: Tree.Tree, index: String) -> Bool:
  Text.choose(Bool, Tree.contains_field(value, "varnullingrels"),
    explicit_nulling(Tree.field(value, "varnullingrels")),
    Lists.any(~String, ~Tree.Tree, ~source_member, Tree.child(Tree.field(query(scope), "jointree"), "fromlist"), index))

def no_returning_null(value: Tree.Tree) -> Bool:
  match value:
    case Tree.Missing{}: True{}
    case Tree.Atom{"0"}: True{}
    case _: False{}

def check_source(source: Maybe<&2, Scope>, +current: Scope, +relation: Tree.Tree, +attribute: String) -> Test:
  match source:
    case Some{context}: Column{context, attribute}
    case None{}:
      Lex.select(Test, Tree.truth(relation, "joinaliasvars"),
        _ => Expression{current, Tree.at(Tree.child(relation, "joinaliasvars"), attribute)},
        _ => Lex.select(Test, Tree.truth(relation, "groupexprs"),
          _ => Expression{current, Tree.at(Tree.child(relation, "groupexprs"), attribute)},
          _ => Lex.select(Test, Tree.truth(relation, "values_lists"),
            _ => EachValue{current, attribute, Tree.child(relation, "values_lists")},
            _ => Known{False{}})))

def relation_test(catalog: Catalog.Catalog, +current: Scope, +relation: Tree.Tree, +attribute: String) -> Test:
  Lex.select(Test, Tree.tagged(relation, "RANGETBLENTRY"),
    _ => Lex.select(Test, Tree.truth(relation, "relid") && Tree.member(relation, "rtekind", "0"),
      _ => Known{Catalog.required_column(catalog, relation, attribute)},
      _ => check_source(source_scope(current, relation), current, relation, attribute)),
    _ => Known{False{}})

def variable(catalog: Catalog.Catalog, +current: Scope, +value: Tree.Tree) -> Test:
  +number = Tree.string(value, "varno")
  Lex.select(Test, Tree.member(value, "varlevelsup", "0") && no_returning_null(Tree.field(value, "varreturningtype")) &&
    Bool.not(Tree.truth(query(current), "groupingSets") || source_nullable(current, value, number)),
    _ => relation_test(catalog, current, Tree.at(Tree.child(query(current), "rtable"), number), Tree.string(value, "varattno")),
    _ => Known{False{}})

def expression_test(name: String, +catalog: Catalog.Catalog, +current: Scope, +value: Tree.Tree) -> Test:
  match name:
    case "CONST": Known{Tree.member(value, "constisnull", "false")}
    case "BOOLEANTEST": Known{True{}}
    case "NULLTEST": Known{True{}}
    case "SUBLINK": Known{Tree.member(value, "subLinkType", "0")}
    case "COALESCEEXPR": Coalesced{current, Tree.child(value, "args")}
    case "CASEEXPR": Conditional{current, Tree.field(value, "defresult"), Tree.child(value, "args")}
    case "AGGREF": Known{String.eq(Catalog.function(catalog, Tree.string(value, "aggfnoid")), "count")}
    case "WINDOWFUNC":
      Known{Catalog.includes(["count", "row_number", "rank", "dense_rank", "percent_rank", "cume_dist"],
        Catalog.function(catalog, Tree.string(value, "winfnoid")))}
    case "FUNCEXPR":
      Known{known(bound(catalog, value)) || (Tree.member(value, "funcvariadic", "false") &&
        Catalog.includes(["json_build_object", "jsonb_build_object", "json_build_array", "jsonb_build_array"],
          Catalog.function(catalog, Tree.string(value, "funcid"))))}
    case "VAR": variable(catalog, current, value)
    case _: Known{False{}}

def column_test(source: Maybe<&2, Scope>, index: String) -> Test:
  match source:
    case Some{context}: Column{context, index}
    case None{}: Known{False{}}

@unsafe
def nonnull(+catalog: Catalog.Catalog, input: Test) -> Bool:
  match input:
    case Known{result}: result
    case Expression{scope, raw}:
      +value = Tree.without_relabel(raw)
      nonnull(catalog, expression_test(Tree.kind(value), catalog, scope, value))
    case Coalesced{_, Nil{}}: False{}
    case Coalesced{+scope, hd <> tail}:
      List.any.if(_ => nonnull(catalog, Coalesced{scope, tail}), nonnull(catalog, Expression{scope, hd}))
    case Conditional{+scope, default_value, branches}:
      List.all.if(_ => nonnull(catalog, EachCase{scope, branches}), nonnull(catalog, Expression{scope, default_value}))
    case EachCase{_, Nil{}}: True{}
    case EachCase{+scope, head <> rest}:
      List.all.if(_ => nonnull(catalog, EachCase{scope, rest}),
        nonnull(catalog, Expression{scope, Tree.field(head, "result")}))
    case EachValue{_, _, Nil{}}: True{}
    case EachValue{+scope, +index, row <> rest}:
      List.all.if(_ => nonnull(catalog, EachValue{scope, index, rest}),
        nonnull(catalog, Expression{scope, Tree.at(Tree.list(row), index)}))
    case Column{+scope, +position}:
      +tree = query(scope)
      +operation = Tree.field(tree, "setOperations")
      Lex.select(Bool, Tree.present(operation), _ => nonnull(catalog, SetBranch{scope, operation, position}),
        _ =>
          +target = Tree.at(Tree.targets(tree), position)
          Tree.present(target) && nonnull(catalog, Expression{scope, Tree.field(target, "expr")}))
    case SetBranch{+scope, +operation, +position}:
      Lex.select(Bool, Tree.tagged(operation, "SETOPERATIONSTMT"),
        _ => nonnull(catalog, SetBranch{scope, Tree.field(operation, "larg"), position}) &&
             nonnull(catalog, SetBranch{scope, Tree.field(operation, "rarg"), position}),
        _ => Tree.tagged(operation, "RANGETBLREF") &&
          nonnull(catalog, column_test(make_scope(scope, Tree.field(Tree.at(Tree.child(query(scope), "rtable"),
            Tree.string(operation, "rtindex")), "subquery")), position)))

def eligible_lookup(+variable: Tree.Tree, +value: Tree.Tree, index: String, collation: String) -> List<&2, String>:
  Text.choose(List<&2, String>, Tree.tagged(variable, "VAR") && Tree.member(variable, "varno", index) &&
    Tree.member(variable, "varlevelsup", "0") && Tree.member(variable, "varcollid", collation) &&
    (Tree.tagged(value, "PARAM") || Tree.tagged(value, "CONST")),
    [Tree.string(variable, "varattno")], [])

def qualification(values: List<&2, Tree.Tree>, +index: String, +collation: String) -> List<&2, String>:
  match values:
    case first <> second <> Nil{}:
      +left = Tree.without_relabel(first)
      +right = Tree.without_relabel(second)
      List.append(&2, String, eligible_lookup(left, right, index, collation),
        eligible_lookup(right, left, index, collation))
    case _: []

@unsafe
def matched(+catalog: Catalog.Catalog, +index: String, candidates: List<&2, Tree.Tree>) -> List<&2, String>:
  match candidates:
    case Nil{}: []
    case +current <> +rest:
      Lex.select(List<&2, String>, Tree.tagged(current, "BOOLEXPR") && Tree.member(current, "boolop", "and"),
        _ => matched(catalog, index, List.append(&2, Tree.Tree, Tree.child(current, "args"), rest)),
        _ =>
          +tail = matched(catalog, index, rest)
          Text.choose(List<&2, String>, Tree.tagged(current, "OPEXPR") &&
              Catalog.is_equality(catalog, Tree.string(current, "opno")),
            List.append(&2, String, qualification(Tree.child(current, "args"), index,
              Tree.string(current, "inputcollid")), tail), tail))

def includes_key(+matched: List<&2, String>, key: String) -> Bool:
  Lists.all(~List<&2, String>, ~String, ~Catalog.includes, String.split(key, ','), matched)

def unique_lookup(+catalog: Catalog.Catalog, condition: Tree.Tree, relation: Tree.Tree, index: String) -> Bool:
  +columns = matched(catalog, index, [condition])
  Lists.any(~List<&2, String>, ~String, ~(found => key => includes_key(found, key)), Catalog.keys(catalog, relation), columns)

def joined(sources: List<&2, Tree.Tree>) -> Tree.Tree:
  match sources:
    case item <> Nil{}: item
    case _: Tree.Missing{}

def optional_if(yes: Bool) -> String:
  Text.choose(String, yes, "optional", "one")

def restrict(+cardinality: String, yes: Bool) -> String:
  Text.choose(String, yes && Bool.not(String.eq(cardinality, "many")), "optional", cardinality)

@unsafe
def cardinality(+catalog: Catalog.Catalog, +current: Scope) -> String:
  +tree = query(current)
  +count = Tree.field(tree, "limitCount")
  +offset = Tree.field(tree, "limitOffset")
  +limit = bound(catalog, count)
  +skips = (Tree.present(offset) && Bool.not(zero(bound(catalog, offset)))) ||
    (Tree.present(count) && (Bool.not(known(limit)) || zero(limit)))
  +condition = Tree.field(Tree.field(tree, "jointree"), "quals")
  +sources = Tree.child(Tree.field(tree, "jointree"), "fromlist")
  +command = Tree.string(tree, "commandType")
  +having = Tree.truth(tree, "havingQual")
  Lex.select(String, Tree.member(tree, "limitOption", "0") && at_most_one(limit), _ => "optional",
    _ => Lex.select(String, Bool.not(Tree.member(tree, "hasTargetSRFs", "false")) ||
        Tree.truth(tree, "setOperations") || Tree.truth(tree, "groupingSets"),
      _ => "many",
      _ => Lex.select(String, String.eq(command, "1") && Tree.member(tree, "hasAggs", "true") &&
          Bool.not(Tree.truth(tree, "groupClause")),
        _ => optional_if(having || skips),
        _ => Lex.select(String, List.is_empty(&2, Tree.Tree, sources),
          _ => Text.choose(String, String.eq(command, "3"), "optional",
                 Text.choose(String, String.eq(command, "1"), optional_if(Tree.present(condition) || skips), "many")),
          _ =>
            +source = joined(sources)
            +index = Tree.string(source, "rtindex")
            +relation = Tree.at(Tree.child(tree, "rtable"), index)
            Lex.select(String, Tree.tagged(source, "RANGETBLREF") && Tree.tagged(relation, "RANGETBLENTRY"),
              _ => Lex.select(String, Catalog.includes(["1", "2", "4"], command) &&
                    Tree.member(relation, "rtekind", "0") && unique_lookup(catalog, condition, relation, index),
                _ => "optional",
                _ => restrict(read_cardinality(source_scope(current, relation), relation,
                    scope => cardinality(catalog, scope)),
                  Bool.not(String.eq(command, "1")) || Tree.present(condition) || having || skips)),
              _ => "many")))))

def read_cardinality(source: Maybe<&2, Scope>, relation: Tree.Tree, recurse: Scope -> String) -> String:
  match source:
    case Some{scope}: recurse(scope)
    case None{}: Text.choose(String, Nat.is_eq(List.length(&2, Tree.Tree, Tree.child(relation, "values_lists")), 1n), "one", "many")

type Facts is Data:
  Facts{mode: String, nullable: List<&2, Bool>, keys: List<&2, Text.Field>, command: String, modifying_cte: Bool}

def columns(count: Nat, +current: Scope, +catalog: Catalog.Catalog, +index: U32) -> List<&2, Bool>:
  match count:
    case 0n: []
    case 1n+n:
      Bool.not(nonnull(catalog, Column{current, U32.show(index)})) <> columns(n, current, catalog, U32.add(index, 1))

def inference(+catalog: Catalog.Catalog, +tree: Tree.Tree, +count: Nat) -> Facts:
  +current : Scope = Scope{tree, []}
  nullability = Lex.select(List<&2, Bool>,
    Nat.is_eq(List.length(&2, Tree.Tree, Tree.targets(tree)), count),
    _ => columns(count, current, catalog, 1), _ => List.replicate(Bool, count, True{}))
  Facts{cardinality(catalog, current), nullability, Keys.infer(catalog, tree), Tree.string(tree, "commandType"),
    Tree.member(tree, "hasModifyingCTE", "true")}

def identities(bindings: Doc.Fields) -> List<&2, Text.Field>:
  match bindings:
    case (id, Json.Str{name}) <> rest: Text.Field{id, "." ++ name} <> identities(rest)
    case _: []

def shared(catalog: Catalog.Catalog, bindings: Json.Json) -> Catalog.Catalog:
  match catalog bindings:
    case Catalog.Catalog{a,b,c,d,e,f,_} Json.Obj{items}: Catalog.Catalog{a,b,c,d,e,f,identities(items)}
    case _ _: catalog

def checked(issue: Maybe<&2, String>, catalog: Catalog.Catalog, tree: Tree.Tree, count: Nat)
            -> Result<&1, &1, U32 & String, Facts>:
  match issue:
    case Some{error}: Fail{(2, error)}
    case None{}: Done{inference(catalog, tree, count)}

def apply_catalog(check: Catalog.Catalog -> Tree.Tree -> Maybe<&2, String>, bindings: Json.Json, result: Result<&1, &1, U32 & String, Catalog.Catalog>, tree: Tree.Tree, count: Nat)
                  -> Result<&1, &1, U32 & String, Facts>:
  match result:
    case Fail{failure}: Fail{failure}
    case Done{+catalog}:
      +query = tree
      +bound = shared(catalog, bindings)
      checked(check(bound, query), bound, query, count)

def infer_bound(check: Catalog.Catalog -> Tree.Tree -> Maybe<&2, String>, bindings: Json.Json, parsed: Result<&2, &2, String, Tree.Tree>, count: Nat) -> IO(Result<&1, &1, U32 & String, Facts>):
  match parsed:
    case Fail{message}:
      do IO<Result<&1, &1, U32 & String, Facts>>:
        return Fail{(2, message)}
    case Done{+tree}:
      do IO<Result<&1, &1, U32 & String, Facts>>:
        catalog : Result<&1, &1, U32 & String, Catalog.Catalog> <- Catalog.load(tree)
        return apply_catalog(check, bindings, catalog, tree, count)

def infer(parsed: Result<&2, &2, String, Tree.Tree>, count: Nat) -> IO(Result<&1, &1, U32 & String, Facts>):
  infer_bound(_ => _ => None{}, Json.Null{}, parsed, count)
