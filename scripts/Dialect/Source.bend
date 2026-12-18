import Base
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Modules is Data:
  Modules{html: String, sql: String, transport: String}

def scan(cursor: Lex.Cursor, kind: Lex.Class) -> Lex.Cursor:
  Lex.rest(Lex.token(cursor, kind))

def first_is_space(cursor: Lex.Cursor) -> Bool:
  match cursor:
    case Lex.Cursor{SCon{c, _}, _}: Lex.horizontal(c)
    case _: False{}

def has_alias(+cursor: Lex.Cursor) -> Bool:
  first_is_space(cursor) && Lex.begins(scan(cursor, Lex.Horizontal{}), "as") &&
    first_is_space(Lex.advance(scan(cursor, Lex.Horizontal{}), 2n))

def find_path_end(text: String, +at: Nat) -> Lex.Cursor:
  match text:
    case SNil{}: Lex.Cursor{"", at}
    case SCon{+c, +tail}:
      Lex.select(Lex.Cursor, Char.is_space(c), _ => Lex.Cursor{SCon{c, tail}, at},
        _ => find_path_end(tail, Nat.add(at, 1n)))

def path_end(cursor: Lex.Cursor) -> Lex.Cursor:
  match cursor:
    case Lex.Cursor{text, at}: find_path_end(text, at)

def section(+begin: Lex.Cursor, end: Lex.Cursor) -> String:
  String.take(Lex.text(begin), Nat.sub(Lex.at(end), Lex.at(begin)))

def alias(imported: Lex.Cursor, +end: Lex.Cursor) -> Maybe<&2, Text.Field>:
  +key = scan(Lex.advance(scan(end, Lex.Horizontal{}), 2n), Lex.Horizontal{})
  +name = section(key, scan(key, Lex.Identifier{}))
  +path = section(imported, end)
  Text.choose(Maybe<&2, Text.Field>, has_alias(end) && String.ends_with(path, ".bend") &&
    Bool.not(String.is_empty(name)), Some{Text.Field{name, path}}, None{})

def start_import(+found: Lex.Cursor, +after: Lex.Cursor) -> Maybe<&2, Text.Field>:
  +entry = scan(after, Lex.Horizontal{})
  Text.choose(Maybe<&2, Text.Field>, Lex.begins(found, "import") && first_is_space(after),
    alias(entry, path_end(entry)), None{})

def import_line(line: String) -> Maybe<&2, Text.Field>:
  +source : Lex.Cursor = Lex.Cursor{line, 0n}
  start_import(source, Lex.advance(source, 6n))

def base_rule(+path: String, modules: Modules) -> Maybe<&2, Text.Field>:
  Modules{html, sql, _} = modules
  Text.choose(Maybe<&2, Text.Field>, String.eq(path, html) || String.ends_with(path,"/bend-web-framework@0.1.2.0/Html.bend"), Some{Text.Field{"Text", "BwfTextNode"}},
    Text.choose(Maybe<&2, Text.Field>, String.eq(path, sql) || String.ends_with(path,"/BwfSession/Sql.bend") || String.ends_with(path,"/bend-web-framework@0.1.2.0/Sql.bend"), Some{Text.Field{"Pair", "BwfRowPair"}}, None{}))

def named_rule(rule: Maybe<&2, Text.Field>, +alias: String, tail: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match rule:
    case None{}: tail
    case Some{Text.Field{old, new}}:
      Text.Field{alias ++ "." ++ old, alias ++ "." ++ new} <> tail

def parent_parts(parts: List<&2, String>) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case _ <> rest: rest

def reduce(parts: List<&2, String>, normalized: List<&2, String>) -> List<&2, String>:
  match parts:
    case Nil{}: List.reverse(&2, String, normalized)
    case "" <> rest: reduce(rest, normalized)
    case "." <> rest: reduce(rest, normalized)
    case ".." <> rest: reduce(rest, parent_parts(normalized))
    case head <> rest: reduce(rest, head <> normalized)

def normalize(path: String) -> String:
  "/" ++ String.join(reduce(String.split(path, '/'), []), "/")

@unsafe
def used_import(parsed: Maybe<&2, Text.Field>, +directory: String, +modules: Modules, rest: List<&2, String>)
                -> IO(List<&2, Text.Field>):
  match parsed:
    case None{}: import_rules(rest, directory, modules)
    case Some{Text.Field{alias, relative}}:
      do IO<List<&2, Text.Field>>:
        found : String <- Host.canonical_path(import_path(directory, relative))
        rules : List<&2, Text.Field> <- import_rules(rest, directory, modules)
        return named_rule(base_rule(normalize(found), modules), alias, rules)

def import_path(directory: String, +path: String) -> String:
  Text.choose(String, String.starts_with(path, "/"), path, directory ++ "/" ++ path)

def import_rules(lines: List<&2, String>, directory: String, modules: Modules) -> IO(List<&2, Text.Field>):
  match lines:
    case Nil{}:
      do IO<List<&2, Text.Field>>:
        return []
    case line <> more: used_import(import_line(line), directory, modules, more)

def local_rule(rule: Maybe<&2, Text.Field>, imported: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match rule:
    case None{}: imported
    case Some{r}: r <> imported

def quote_end(result: Maybe<&2, Lex.Cursor>, start: Lex.Cursor) -> Lex.Cursor:
  match result:
    case None{}: Lex.advance(start, 1n)
    case Some{end}: end

def block_end(result: Maybe<&2, Lex.Cursor>, +start: Lex.Cursor) -> Lex.Cursor:
  match result:
    case None{}: scan(start, Lex.Line{})
    case Some{end}: end

def closes(current: Lex.Cursor) -> Bool:
  match current:
    case Lex.Cursor{SCon{'{', _}, _}: True{}
    case Lex.Cursor{SCon{'(', _}, _}: True{}
    case _: False{}

@unsafe
def rewrite(+text: String, +rules: List<&2, Text.Field>) -> String:
  match text:
    case SNil{}: ""
    case SCon{+head, +tail}:
      +start : Lex.Cursor = Lex.Cursor{text, 0n}
      Lex.select(String, Lex.identifier_start(head), _ => rewrite_name(start, scan(start, Lex.Qualified{}), rules),
        _ => Lex.select(String, Char.is_eq(head, '"') || Char.is_eq(head, '\''),
          _ => keep(start, quote_end(Lex.quote(start, True{}, False{}), start), rules),
          _ => Lex.select(String, String.starts_with(text, "#{"),
            _ => keep(start, block_end(Lex.until("#}", String.drop(text, 2n), 2n), start), rules),
            _ => Lex.select(String, Char.is_eq(head, '#'), _ => keep(start, scan(start, Lex.Line{}), rules),
              _ => SCon{head, rewrite(tail, rules)}))))

def keep(start: Lex.Cursor, +following: Lex.Cursor, rules: List<&2, Text.Field>) -> String:
  section(start, following) ++ rewrite(Lex.text(following), rules)

def rewrite_name(start: Lex.Cursor, +end: Lex.Cursor, +rules: List<&2, Text.Field>) -> String:
  +name = section(start, end)
  Text.choose(String, closes(scan(end, Lex.Whitespace{})), Text.value_or(Text.lookup(rules, name), name), name) ++
    rewrite(Lex.text(end), rules)

@unsafe
def transport_patch(+source: String) -> String:
  match source:
    case SNil{}: ""
    case SCon{+first, tail}:
      +old : String = "def SendFailure() -> Type:\n  U32 & String"
      Lex.select(String, String.starts_with(source, old),
        _ => "def SendFailure() -> Type:\n  (U32 & String) & List<&2, U32>" ++ transport_patch(String.drop(source, String.length(old))),
        _ => SCon{first, transport_patch(tail)})

def is_transport(path: String, modules: Modules) -> Bool:
  match modules:
    case Modules{_, _, tcp}: String.eq(path, tcp)

def adapted(+path: String, +text: String, +modules: Modules) -> IO(String):
  do IO<String>:
    imports : List<&2, Text.Field> <- import_rules(String.lines(text), Host.parent(path), modules)
    +rules : List<&2, Text.Field> = local_rule(base_rule(path, modules), imports)
    +contents : String = Lex.select(String, List.is_empty(&2, Text.Field, rules), _ => text, _ => rewrite(text, rules))
    return Lex.select(String, is_transport(path, modules), _ => transport_patch(contents), _ => contents)
