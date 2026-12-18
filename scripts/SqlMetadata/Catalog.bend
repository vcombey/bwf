import Base
import ./Postgres.bend as Pg
import ./Tree.bend as Tree
import ../Tooling/Lists.bend as Lists
import ../../libs/http/Text.bend as Text
import ../../libs/openapi/Url.bend as Url

type Catalog is Data:
  Catalog{required: List<&2, Text.Field>, unique: List<&2, Text.Field>, inherited: List<&2, String>,
          functions: List<&2, Text.Field>, casts: List<&2, String>, equals: List<&2, String>, nominal: List<&2, Text.Field>}

def fields(entries: List<&2, Sigma<&2, &2, String, _ => Tree.Tree>>) -> List<&2, Tree.Tree>:
  match entries:
    case Nil{}: []
    case (_, value) <> rest: value <> fields(rest)

def append_id(+id: String, +ids: List<&2, String>, parsed: Result<&2, &2, String, U32>) -> List<&2, String>:
  match parsed:
    case Fail{_}: ids
    case Done{_}:
      Text.choose(List<&2, String>, List.contains(~String, ~String.eq, ids, id), ids, id <> ids)

@unsafe
def relations(todo: List<&2, Tree.Tree>, +found: List<&2, String>) -> List<&2, String>:
  match todo:
    case Nil{}: found
    case Tree.Group{items} <> rest: relations(List.append(&2, Tree.Tree, items, rest), found)
    case Tree.Node{_, +entries} <> rest:
      +id = Tree.atom(Tree.get(entries, "relid"))
      relations(List.append(&2, Tree.Tree, fields(entries), rest), append_id(id, found, Url.parse_u32(id)))
    case _ <> rest: relations(rest, found)

def load_query(root: Tree.Tree) -> String:
  +ids = String.join(relations([root], []), ",")
  "select 'required', a.attrelid::text, a.attnum::text " ++
  "from pg_catalog.pg_attribute a join pg_catalog.pg_class c on c.oid = a.attrelid " ++
  "where c.oid = any(array[" ++ ids ++ "]::oid[]) and c.relkind in ('r', 'p') and a.attnum > 0 " ++
  "and not a.attisdropped and a.attnotnull and not exists (" ++
  "select 1 from pg_catalog.pg_constraint n where n.conrelid = a.attrelid and n.contype = 'n' " ++
  "and not n.convalidated and n.conkey = array[a.attnum]) " ++
  "union all select 'inherit', i.inhparent::text, '' from pg_catalog.pg_inherits i " ++
  "join pg_catalog.pg_class c on c.oid = i.inhparent " ++
  "where i.inhparent = any(array[" ++ ids ++ "]::oid[]) and c.relkind <> 'p' " ++
  "union all select 'key', c.conrelid::text, array_to_string(c.conkey, ',') " ++
  "from pg_catalog.pg_constraint c join pg_catalog.pg_index i on i.indexrelid = c.conindid " ++
  "where c.conrelid = any(array[" ++ ids ++ "]::oid[]) and c.contype in ('p', 'u') and c.convalidated " ++
  "and not c.condeferrable and i.indisvalid and i.indimmediate and not exists (" ++
  "select from unnest(i.indclass::oid[]) as x(oid) join pg_catalog.pg_opclass o using (oid) " ++
  "where not o.opcdefault or o.opcnamespace <> 'pg_catalog'::regnamespace) " ++
  "union all select 'function', oid::text, proname::text from pg_catalog.pg_proc " ++
  "where pronamespace = 'pg_catalog'::regnamespace and proname in (" ++
  "'count', 'row_number', 'rank', 'dense_rank', 'percent_rank', 'cume_dist', " ++
  "'json_build_object', 'jsonb_build_object', 'json_build_array', 'jsonb_build_array') " ++
  "union all select 'cast', castfunc::text, '' from pg_catalog.pg_cast " ++
  "where castsource in ('smallint'::regtype, 'integer'::regtype) and casttarget = 'bigint'::regtype " ++
  "union all select 'equals', oid::text, '' from pg_catalog.pg_operator " ++
  "where oprnamespace = 'pg_catalog'::regnamespace and oprname = '=' and oprleft = oprright " ++
  "union all select 'equals', '<>' || oid::text, '' from pg_catalog.pg_operator " ++
  "where oprnamespace = 'pg_catalog'::regnamespace and oprname = '<>' and oprleft = oprright " ++
  "union all select 'nominal', c.conrelid::text || '.' || c.conkey[1]::text, " ++
  "min(case when n.nspname = 'public' then t.relname::text else n.nspname::text || '.' || t.relname::text end) " ++
  "from pg_catalog.pg_constraint c join pg_catalog.pg_class t " ++
  "on t.oid = case when c.contype = 'f' then c.confrelid else c.conrelid end " ++
  "join pg_catalog.pg_namespace n on n.oid = t.relnamespace " ++
  "where c.conrelid = any(array[" ++ ids ++ "]::oid[]) and cardinality(c.conkey) = 1 " ++
  "and c.contype in ('p', 'f') and c.convalidated " ++
  "group by c.conrelid, c.conkey[1] having count(distinct (n.nspname, t.relname)) = 1"

def add_row(kind: String, id: String, value: String, required: List<&2, Text.Field>,
            keys: List<&2, Text.Field>, inherits: List<&2, String>,
            functions: List<&2, Text.Field>, casts: List<&2, String>, equals: List<&2, String>, ids: List<&2, Text.Field>) -> Catalog:
  match kind:
    case "required": Catalog{Text.Field{id, value} <> required, keys, inherits, functions, casts, equals, ids}
    case "key": Catalog{required, Text.Field{id, value} <> keys, inherits, functions, casts, equals, ids}
    case "inherit": Catalog{required, keys, id <> inherits, functions, casts, equals, ids}
    case "function": Catalog{required, keys, inherits, Text.Field{id, value} <> functions, casts, equals, ids}
    case "cast": Catalog{required, keys, inherits, functions, id <> casts, equals, ids}
    case "equals": Catalog{required, keys, inherits, functions, casts, id <> equals, ids}
    case "nominal": Catalog{required, keys, inherits, functions, casts, equals, Text.Field{id, value} <> ids}
    case _: Catalog{required, keys, inherits, functions, casts, equals, ids}

def add(change: String, id: String, value: String, current: Catalog) -> Catalog:
  match current:
    case Catalog{required, unique, inherited, functions, casts, equals, ids}:
      add_row(change, id, value, required, unique, inherited, functions, casts, equals, ids)

def parse(rows: Pg.Rows, contents: Catalog) -> Catalog:
  match rows:
    case Nil{}: contents
    case (Some{kind} <> Some{id} <> Some{value} <> Nil{}) <> rest: parse(rest, add(kind, id, value, contents))
    case _ <> rest: parse(rest, contents)

def parse_result(result: Result<&1, &1, U32 & String, Pg.Rows>) -> Result<&1, &1, U32 & String, Catalog>:
  match result:
    case Fail{error}: Fail{error}
    case Done{rows}: Done{parse(rows, Catalog{[], [], [], [], [], [], []})}

def load(query: Tree.Tree) -> IO(Result<&1, &1, U32 & String, Catalog>):
  do IO<Result<&1, &1, U32 & String, Catalog>>:
    result : Result<&1, &1, U32 & String, Pg.Rows> <- Pg.query(load_query(query))
    return parse_result(result)

def includes(list: List<&2, String>, item: String) -> Bool:
  List.contains(~String, ~String.eq, list, item)

def constrained(+relation: Tree.Tree, inherited: List<&2, String>) -> Bool:
  Tree.member(relation, "inh", "false") || Bool.not(includes(inherited, Tree.string(relation, "relid")))

def match_field(expected: Text.Field, field: Text.Field) -> Bool:
  match expected field:
    case Text.Field{id, column} Text.Field{name, value}: String.eq(name, id) && String.eq(value, column)

def required_column(catalog: Catalog, +relation: Tree.Tree, +attribute: String) -> Bool:
  match catalog:
    case Catalog{required, _, inherited, _, _, _, _}:
      +id = Tree.string(relation, "relid")
      constrained(relation, inherited) && Lists.any(~Text.Field, ~Text.Field, ~match_field, required, Text.Field{id, attribute})

def matching_keys(keys: List<&2, Text.Field>, +relation: String) -> List<&2, String>:
  match keys:
    case Nil{}: []
    case Text.Field{id, +key} <> rest:
      +tail = matching_keys(rest, relation)
      Text.choose(List<&2, String>, String.eq(id, relation), key <> tail, tail)

def keys(catalog: Catalog, +relation: Tree.Tree) -> List<&2, String>:
  match catalog:
    case Catalog{_, keys, inherited, _, _, _, _}:
      Text.choose(List<&2, String>, constrained(relation, inherited),
        matching_keys(keys, Tree.string(relation, "relid")), [])

def function(catalog: Catalog, oid: String) -> String:
  match catalog:
    case Catalog{_, _, _, names, _, _, _}: Text.value_or(Text.lookup(names, oid), "")

def is_cast(catalog: Catalog, oid: String) -> Bool:
  match catalog:
    case Catalog{_, _, _, _, casts, _, _}: includes(casts, oid)

def is_equality(catalog: Catalog, oid: String) -> Bool:
  match catalog:
    case Catalog{_, _, _, _, _, equals, _}: includes(equals, oid)

def nominal(catalog: Catalog, oid: String, attribute: String) -> Maybe<&2, String>:
  match catalog:
    case Catalog{_, _, _, _, _, _, fields}: Text.lookup(fields, oid ++ "." ++ attribute)
