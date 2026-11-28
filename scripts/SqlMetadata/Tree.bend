import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

type Tree is Data:
  Missing{}
  Atom{text: String}
  Group{items: List<&2, Tree>}
  Node{tag: String, fields: List<&2, Sigma<&2, &2, String, _ => Tree>>}

type Frame is Data:
  Frame{closer: Char, reversed: List<&2, Tree>}

def get(fields: List<&2, Sigma<&2, &2, String, _ => Tree>>, +name: String) -> Tree:
  match fields:
    case Nil{}: Missing{}
    case (key, value) <> rest:
      Text.choose(Tree, String.eq(key, name), value, get(rest, name))

def field(node: Tree, name: String) -> Tree:
  match node:
    case Node{_, fields}: get(fields, name)
    case _: Missing{}

def list(tree: Tree) -> List<&2, Tree>:
  match tree:
    case Group{values}: values
    case _: []

def child(tree: Tree, name: String) -> List<&2, Tree>:
  list(field(tree, name))

def atom(tree: Tree) -> String:
  match tree:
    case Atom{value}: value
    case _: ""

def string(tree: Tree, name: String) -> String:
  atom(field(tree, name))

def kind(tree: Tree) -> String:
  match tree:
    case Node{name, _}: name
    case _: ""

def tagged(tree: Tree, name: String) -> Bool:
  String.eq(kind(tree), name)

def present(tree: Tree) -> Bool:
  match tree:
    case Missing{}: False{}
    case Atom{value}: Bool.not(String.is_empty(value))
    case Group{values}: Bool.not(List.is_empty(&2, Tree, values))
    case Node{_, _}: True{}

def has_field(fields: List<&2, Sigma<&2, &2, String, _ => Tree>>, +name: String) -> Bool:
  match fields:
    case Nil{}: False{}
    case (key, _) <> rest:
      String.eq(key, name) || has_field(rest, name)

def contains_field(node: Tree, name: String) -> Bool:
  match node:
    case Node{_, fields}: has_field(fields, name)
    case _: False{}

def lookup_index(value: Maybe<&2, Tree>) -> Tree:
  match value:
    case Some{item}: item
    case None{}: Missing{}

def index_number(items: List<&2, Tree>, number: Result<&2, &2, String, U32>) -> Tree:
  match number:
    case Done{0}: Missing{}
    case Done{one_based}: lookup_index(List.get(&2, Tree, items, U32.to_nat(U32.sub(one_based, 1))))
    case Fail{_}: Missing{}

def at(items: List<&2, Tree>, number: String) -> Tree:
  index_number(items, Url.parse_u32(number))

def member(+item: Tree, +key: String, value: String) -> Bool:
  String.eq(string(item, key), value)

def truth(item: Tree, key: String) -> Bool:
  present(field(item, key))

def store(pending: String, item: Tree, fields: List<&2, Sigma<&2, &2, String, _ => Tree>>) -> List<&2, Sigma<&2, &2, String, _ => Tree>>:
  match pending:
    case SNil{}: fields
    case _: (pending, item) <> fields

def no_pending(value: Tree, +fields: List<&2, Sigma<&2, &2, String, _ => Tree>>) -> List<&2, Sigma<&2, &2, String, _ => Tree>>:
  match value:
    case Group{items}:
      Text.choose(List<&2, Sigma<&2, &2, String, _ => Tree>>, has_field(fields, "constvalue"), ("constbytes", Group{items}) <> fields, fields)
    case _: fields

def attributes(items: List<&2, Tree>, +pending: String, +fields: List<&2, Sigma<&2, &2, String, _ => Tree>>) -> List<&2, Sigma<&2, &2, String, _ => Tree>>:
  match items pending:
    case Nil{} _: fields
    case Atom{SCon{':', key}} <> rest SNil{}: attributes(rest, key, fields)
    case item <> rest SNil{}: attributes(rest, "", no_pending(item, fields))
    case item <> rest _: attributes(rest, "", store(pending, item, fields))

def finish_node(items: List<&2, Tree>) -> Tree:
  match items:
    case Atom{name} <> rest: Node{name, attributes(rest, "", [])}
    case _: Missing{}

def finish(+closer: Char, +reversed: List<&2, Tree>) -> Tree:
  +items = List.reverse(&2, Tree, reversed)
  Text.choose(Tree, Char.is_eq(closer, '}'), finish_node(items), Group{items})

def push(item: Tree, stack: List<&2, Frame>) -> List<&2, Frame>:
  match stack:
    case Nil{}: [Frame{Chr{0}, [item]}]
    case Frame{closer, reversed} <> rest: Frame{closer, item <> reversed} <> rest

def current(+value: String) -> Tree:
  Text.choose(Tree, String.eq(value, "<>"), Missing{}, Atom{value})

def split_token(token: String, tokens: List<&2, String>) -> List<&2, String>:
  match token:
    case SNil{}: tokens
    case _: String.reverse(token) <> tokens

def bracket(+c: Char) -> Bool:
  String.contains("{}()[]", Char.show(c))

def lex(+input: String, +word: String, +tokens: List<&2, String>) -> List<&2, String>:
  match input:
    case SNil{}: List.reverse(&2, String, split_token(word, tokens))
    case SCon{'\\', SCon{c, rest}}: lex(rest, SCon{c, SCon{'\\', word}}, tokens)
    case SCon{+c, +rest}:
      Lex.select(List<&2, String>, Char.is_space(c), _ => lex(rest, "", split_token(word, tokens)),
        _ => Lex.select(List<&2, String>, bracket(c),
          _ => lex(rest, "", Char.show(c) <> split_token(word, tokens)), _ => lex(rest, SCon{c, word}, tokens)))

def root(items: List<&2, Frame>) -> Result<&2, &2, String, Tree>:
  match items:
    case Frame{_, [Group{[Group{[Node{"QUERY", fields}]}]}]} <> Nil{}:
      +query : Tree = Node{"QUERY", fields}
      Text.choose(Result<&2, &2, String, Tree>,
        List.contains(~String, ~String.eq, ["1", "2", "3", "4", "5"], string(query, "commandType")),
        Done{query}, Fail{"Expected a PostgreSQL query or data modification"})
    case Frame{_, _} <> Nil{}: Fail{"Expected one analyzed PostgreSQL statement"}
    case _: Fail{"Truncated PostgreSQL query tree"}

def parse(tokens: List<&2, String>, +stack: List<&2, Frame>) -> Result<&2, &2, String, Tree>:
  match tokens stack:
    case Nil{} _: root(stack)
    case "{" <> rest _: parse(rest, Frame{'}', []} <> stack)
    case "(" <> rest _: parse(rest, Frame{')', []} <> stack)
    case "[" <> rest _: parse(rest, Frame{']', []} <> stack)
    case +item <> +rest Frame{+expected, +values} <> +parent:
      Lex.select(Result<&2, &2, String, Tree>, String.eq(item, Char.show(expected)),
        _ => parse(rest, push(finish(expected, values), parent)),
        _ => parse(rest, Frame{expected, current(item) <> values} <> parent))
    case _ _: Fail{"Expected one analyzed PostgreSQL statement"}

def query(serialized: String) -> Result<&2, &2, String, Tree>:
  parse(lex(serialized, "", []), [Frame{Chr{0}, []}])

def real_targets(items: List<&2, Tree>) -> List<&2, Tree>:
  match items:
    case Nil{}: []
    case +target <> rest:
      +tail = real_targets(rest)
      Text.choose(List<&2, Tree>, member(target, "resjunk", "false"), target <> tail, tail)

def targets(+item: Tree) -> List<&2, Tree>:
  +returning = field(item, "returningClause")
  Text.choose(List<&2, Tree>, member(item, "commandType", "1"), real_targets(child(item, "targetList")),
    Text.choose(List<&2, Tree>, present(returning), real_targets(child(returning, "exprs")),
      real_targets(child(item, "returningList"))))

@unsafe
def without_relabel(+item: Tree) -> Tree:
  Lex.select(Tree, tagged(item, "RELABELTYPE"), _ => without_relabel(field(item, "arg")), _ => item)
