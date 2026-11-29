import Base
import ./Catalog.bend as Catalog
import ./Postgres.bend as Pg
import ./Tree.bend as Tree
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

def add_id(+node: Tree.Tree, key: String, ids: List<&2, String>) -> List<&2, String>:
  +value = Tree.string(node, key)
  Catalog.append_id(value, ids, Url.parse_u32(value))

@unsafe
def dependencies(todo: List<&2, Tree.Tree>, +relations: List<&2, String>, +functions: List<&2, String>)
    -> Sigma<&2, &2, List<&2, String>, _ => List<&2, String>>:
  match todo:
    case Nil{}: (relations, functions)
    case Tree.Group{items} <> rest:
      dependencies(List.append(&2, Tree.Tree, items, rest), relations, functions)
    case Tree.Node{+tag, +fields} <> rest:
      +node : Tree.Tree = Tree.Node{tag, fields}
      tables = Text.choose(List<&2, String>, String.eq(tag, "RANGETBLENTRY") && Tree.member(node, "rtekind", "0"),
        add_id(node, "relid", relations), relations)
      calls = add_id(node, "funcid", add_id(node, "aggfnoid", add_id(node, "winfnoid", add_id(node, "opfuncid", functions))))
      dependencies(List.append(&2, Tree.Tree, Catalog.fields(fields), rest), tables, calls)
    case _ <> rest: dependencies(rest, relations, functions)

def oid_array(ids: List<&2, String>) -> String:
  "array[" ++ String.join(ids, ",") ++ "]::oid[]"

def statement(relations: List<&2, String>, functions: List<&2, String>) -> String:
  "select case when relkind = 'r' and not relhassubclass and not relrowsecurity then " ++
    "case when n.nspname='public' then quote_ident(c.relname) else format('%I.%I',n.nspname,c.relname) end else '*' end as dependency " ++
    "from pg_catalog.pg_class c join pg_catalog.pg_namespace n on n.oid=c.relnamespace where c.oid = any(" ++ oid_array(relations) ++ ") " ++
    "union select '*' from pg_catalog.pg_proc where pronamespace <> 'pg_catalog'::regnamespace and oid = any(" ++
    oid_array(functions) ++ ") order by dependency"

def names(rows: Pg.Rows) -> List<&2, String>:
  match rows:
    case Nil{}: []
    case [Some{value}] <> rest: value <> names(rest)
    case _ <> rest: names(rest)

def load(ids: Sigma<&2, &2, List<&2, String>, _ => List<&2, String>>) -> IO(List<&2, String>):
  (relations, functions) = ids
  do IO<List<&2, String>>:
    rows : Pg.Rows <- IO.try(Pg.Rows, Pg.query(statement(relations, functions)))
    return names(rows)

def tables(query: Result<&2, &2, String, Tree.Tree>) -> IO(List<&2, String>):
  match query:
    case Done{+tree}:
      Text.choose(IO(List<&2, String>), Tree.member(tree, "commandType", "1"),
        load(dependencies([tree], [], [])), do IO<List<&2, String>>: return ["*"])
    case Fail{_}:
      do IO<List<&2, String>>:
        return ["*"]
