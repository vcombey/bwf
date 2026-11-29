import Base
import ../../libs/json/Json.bend as Json

type Change<-table: String, -Row: Data> is Data:
  Insert{new: Row}
  Update{old: Row, new: Row}
  Delete{old: Row}

type Batch<-Changes: Data> is Type:
  Batch{tables: List<&2, String>, decode: List<&2, Json.Json> -> Maybe<&2, Changes>}

type Filter is Type:
  Filter{tables: List<&2, String>, should_refresh: List<&2, Json.Json> -> Bool}

def decoded_row(-Row: Data, projection: Maybe<&2, Row>) -> Maybe<&2, Maybe<&2, Row>>:
  match projection:
    case Some{value}: Some{Some{value}}
    case None{}: None{}

def decode_row(-Row: Data, decode: Json.Json -> Maybe<&2, Row>, field: Maybe<&2, Json.Json>) -> Maybe<&2, Maybe<&2, Row>>:
  match field:
    case Some{Json.Null{}}: Some{None{}}
    case Some{Json.Obj{fields}}: decoded_row(Row, decode(Json.Obj{fields}))
    case _: None{}

def change_rows(-table: String, -Row: Data, op: Maybe<&2, Json.Json>, old: Maybe<&2, Row>, new: Maybe<&2, Row>) -> Maybe<&2, Change<table, Row>>:
  match op old new:
    case Some{Json.Str{"insert"}} None{} Some{after}: Some{Insert{after}}
    case Some{Json.Str{"update"}} Some{before} Some{after}: Some{Update{before, after}}
    case Some{Json.Str{"delete"}} Some{before} None{}: Some{Delete{before}}
    case _ _ _: None{}

def decode_change(~Row: Data, ~decode: Json.Json -> Maybe<&2, Row>, -table: String, +event: Json.Json) -> Maybe<&2, Change<table, Row>>:
  do Maybe<&2, Change<table, Row>>:
    before : Maybe<&2, Row> <- decode_row(Row, decode, Json.field(event, "old"))
    after : Maybe<&2, Row> <- decode_row(Row, decode, Json.field(event, "new"))
    change_rows(table, Row, Json.field(event, "op"), before, after)

def decode_changes(~Row: Data, ~decode: Json.Json -> Maybe<&2, Row>, -table: String, events: List<&2, Json.Json>) -> Maybe<&2, List<&2, Change<table, Row>>>:
  match events:
    case Nil{}: Some{[]}
    case event <> rest:
      do Maybe<&2, List<&2, Change<table, Row>>>:
        change : Change<table, Row> <- decode_change(~Row, ~decode, table, event)
        tail : List<&2, Change<table, Row>> <- decode_changes(~Row, ~decode, table, rest)
        return change <> tail

def touches(~Row: Data, ~Key: Data, ~relevant: Key -> Row -> Bool, -table: String, +key: Key, change: Change<table, Row>) -> Bool:
  match change:
    case Insert{after}: relevant(key, after)
    case Update{before, after}: relevant(key, before) || relevant(key, after)
    case Delete{before}: relevant(key, before)

def any_change(~Row: Data, ~Key: Data, ~relevant: Key -> Row -> Bool, -table: String, +key: Key, changes: List<&2, Change<table, Row>>) -> Bool:
  match changes:
    case Nil{}: False{}
    case change <> rest: touches(~Row, ~Key, ~relevant, table, key, change) || any_change(~Row, ~Key, ~relevant, table, key, rest)

def has_table(+name: String, tables: List<&2, String>) -> Bool:
  match tables:
    case Nil{}: False{}
    case table <> rest: String.eq(name, table) || has_table(name, rest)

def is_table(name: Maybe<&2, Json.Json>, tables: List<&2, String>) -> Bool:
  match name:
    case Some{Json.Str{other}}: has_table(other, tables)
    case _: False{}

def partition(tail: List<&2, Json.Json> & List<&2, Json.Json>, same: Bool, event: Json.Json) -> List<&2, Json.Json> & List<&2, Json.Json>:
  (matching, other) = tail
  match same:
    case True{}: (event <> matching, other)
    case False{}: (matching, event <> other)

def table_events(+tables: List<&2, String>, events: List<&2, Json.Json>) -> List<&2, Json.Json> & List<&2, Json.Json>:
  match events:
    case Nil{}: ([], [])
    case +event <> rest: partition(table_events(tables, rest), is_table(Json.field(event, "table"), tables), event)

def decode_group(~Row: Data, ~decode: Json.Json -> Maybe<&2, Row>, -table: String, group: List<&2, Json.Json> & List<&2, Json.Json>) -> Maybe<&2, List<&2, Change<table, Row>>>:
  (matching, _) = group
  decode_changes(~Row, ~decode, table, matching)

def changes(~Row: Data, ~decode: Json.Json -> Maybe<&2, Row>, +table: String) -> Batch<List<&2, Change<table, Row>>>:
  Batch{[table], events => decode_group(~Row, ~decode, table, table_events([table], events))}

def decode_both(-Left: Data, -Right: Data, a: Maybe<&2, Left>, b: Maybe<&2, Right>) -> Maybe<&2, Sigma<&2, &2, Left, _ => Right>>:
  match a b:
    case Some{left} Some{right}: Some{(left, right)}
    case _ _: None{}

def both(~Left: Data, ~Right: Data, left: Batch<Left>, right: Batch<Right>) -> Batch<Sigma<&2, &2, Left, _ => Right>>:
  Batch{left_tables, decode_left} = left
  Batch{right_tables, decode_right} = right
  Batch{List.append(&2, String, left_tables, right_tables), +events => decode_both(Left, Right, decode_left(events), decode_right(events))}

def decide_batch(-Changes: Data, decoded: Maybe<&2, Changes>, should_refresh: Changes -> Bool) -> Bool:
  match decoded:
    case Some{values}: should_refresh(values)
    case None{}: True{}

def run_batch(-Changes: Data, events: List<&2, Json.Json>, decode: List<&2, Json.Json> -> Maybe<&2, Changes>, should_refresh: Changes -> Bool) -> Bool:
  match events:
    case Nil{}: False{}
    case present: decide_batch(Changes, decode(present), should_refresh)

def filter_batch(~Changes: Data, batch: Batch<Changes>, should_refresh: Changes -> Bool) -> Filter:
  Batch{tables, decode} = batch
  Filter{tables, events => run_batch(Changes, events, decode, should_refresh)}

def decide_payload(payload: Result<&2, &2, String, Json.Json>, predicate: List<&2, Json.Json> -> Bool) -> Bool:
  match payload:
    case Done{Json.Arr{events}}: predicate(events)
    case _: True{}

def decide(changes: String, predicate: List<&2, Json.Json> -> Bool) -> Bool:
  decide_payload(Json.parse(changes), predicate)

# A single table has one change type. Each additional table adds one alternative.
def selection(~T: Data, ~item: T -> Data, tables: List<&2, T>) -> Data:
  match tables:
    case Nil{}: Empty
    case table <> Nil{}: item(table)
    case table <> next <> rest: Either<&2, &2, item(table), selection(~T, ~item, next <> rest)>

def decode_selection(~T: Data, ~item: T -> Data, ~name: T -> String,
                     ~decode: @t: T -> Json.Json -> Maybe<&2, item(t)>,
                     tables: List<&2, T>, +key: String, +event: Json.Json) -> Maybe<&2, selection(~T, ~item, tables)>:
  match tables:
    case Nil{}: None{}
    case +table <> Nil{}:
      Bool.pick(Unit -> Maybe<&2, item(table)>, String.eq(name(table), key), _ => decode(table, event), _ => None{})(Unit{})
    case +table <> +next <> +rest:
      -Tail = selection(~T, ~item, next <> rest)
      -Choice = Either<&2, &2, item(table), Tail>
      Bool.pick(Unit -> Maybe<&2, Choice>, String.eq(name(table), key),
        _ => Maybe.map(&2, item(table), Choice, x => Inl{x}, decode(table, event)),
        _ => Maybe.map(&2, Tail, Choice, x => Inr{x}, decode_selection(~T, ~item, ~name, ~decode, next <> rest, key, event)))(Unit{})

def decode_events(~T: Data, ~change: List<&2, T> -> Data,
                  ~decode: @ts: List<&2, T> -> Json.Json -> Maybe<&2, change(ts)>,
                  +tables: List<&2, T>, events: List<&2, Json.Json>) -> Maybe<&2, List<&2, change(tables)>>:
  match events:
    case Nil{}: Some{[]}
    case event <> rest:
      do Maybe<&2, List<&2, change(tables)>>:
        head : change(tables) <- decode(tables, event)
        tail : List<&2, change(tables)> <- decode_events(~T, ~change, ~decode, tables, rest)
        return head <> tail

def table_names(~T: Data, ~name: T -> String, tables: List<&2, T>) -> List<&2, String>:
  match tables:
    case Nil{}: []
    case table <> rest: name(table) <> table_names(~T, ~name, rest)

# The table list determines the number and types of the predicate's arguments.
def list_predicate(~T: Data, ~group: T -> Data, tables: List<&2, T>) -> Type:
  match tables:
    case Nil{}: Bool
    case table <> rest: group(table) -> list_predicate(~T, ~group, rest)

def decode_batch(-A: Data, batch: Batch<A>, events: List<&2, Json.Json>) -> Maybe<&2, A>:
  Batch{_, decode} = batch
  decode(events)

def apply_lists(~T: Data, ~group: T -> Data, ~batch: @t: T -> Batch<group(t)>,
                tables: List<&2, T>, predicate: list_predicate(~T, ~group, tables), +events: List<&2, Json.Json>) -> Bool:
  match tables:
    case Nil{}: predicate
    case +table <> rest:
      decide_batch(group(table), decode_batch(group(table), batch(table), events),
        rows => apply_lists(~T, ~group, ~batch, rest, predicate(rows), events))

def declared_events(+names: List<&2, String>, events: List<&2, Json.Json>) -> Bool:
  match events:
    case Nil{}: True{}
    case event <> rest: is_table(Json.field(event, "table"), names) && declared_events(names, rest)

def watch_lists(~T: Data, ~group: T -> Data, ~batch: @t: T -> Batch<group(t)>, ~name: T -> String,
                +tables: List<&2, T>, predicate: list_predicate(~T, ~group, tables)) -> Filter:
  +names = table_names(~T, ~name, tables)
  Filter{names, +events => Bool.not(declared_events(names, events)) || apply_lists(~T, ~group, ~batch, tables, predicate, events)}

def watch(~T: Data, ~change: List<&2, T> -> Data, ~name: T -> String,
          ~decode: @ts: List<&2, T> -> Json.Json -> Maybe<&2, change(ts)>,
          +tables: List<&2, T>, predicate: List<&2, change(tables)> -> Bool) -> Filter:
  Filter{table_names(~T, ~name, tables), events => decide_batch(List<&2, change(tables)>,
    decode_events(~T, ~change, ~decode, tables, events), predicate)}

# PostgreSQL sends JSON values. Keep numeric text intact until the SQL codec runs.
def maybe_value(-A: Data, result: Result<&2, &2, String, A>) -> Maybe<&2, A>:
  match result:
    case Done{item}: Some{item}
    case Fail{_}: None{}

type CellKind is Data:
  TextCell{}
  BoolCell{}
  NumericCell{}
  JsonCell{}

def json_cell(kind: CellKind, value: Json.Json) -> Maybe<&2, String>:
  match kind value:
    case BoolCell{} Json.Boolean{True{}}: Some{"t"}
    case BoolCell{} Json.Boolean{False{}}: Some{"f"}
    case NumericCell{} Json.Number{s}: Some{s}
    case NumericCell{} Json.Str{s}: Some{s}
    case JsonCell{} v: maybe_value(String, Json.render(v))
    case TextCell{} Json.Str{s}: Some{s}
    case _ _: None{}

def scalar(-A: Data, kind: CellKind, decode: Maybe<&2, String> -> Result<&2, &2, String, A>, value: Json.Json) -> Maybe<&2, A>:
  maybe_value(A, decode(json_cell(kind, value)))

# to_jsonb encodes both a SQL NULL and the JSON value null as null.
# Where the model distinguishes them, request a fresh render.
def nullable(-A: Data, decode: Json.Json -> Maybe<&2, A>, ambiguous_null: Bool, value: Json.Json) -> Maybe<&2, Maybe<&2, A>>:
  match ambiguous_null value:
    case True{} Json.Null{}: None{}
    case False{} Json.Null{}: Some{None{}}
    case _ other: decoded_row(A, decode(other))

def elements(~A: Data, ~decode: Json.Json -> Maybe<&2, A>, +ambiguous_null: Bool, items: List<&2, Json.Json>) -> Maybe<&2, List<&2, Maybe<&2, A>>>:
  match items:
    case Nil{}: Some{[]}
    case head <> tail:
      do Maybe<&2, List<&2, Maybe<&2, A>>>:
        x : Maybe<&2, A> <- nullable(A, decode, ambiguous_null, head)
        xs : List<&2, Maybe<&2, A>> <- elements(~A, ~decode, ambiguous_null, tail)
        return x <> xs

def array(~A: Data, ~decode: Json.Json -> Maybe<&2, A>, ambiguous_null: Bool, value: Json.Json) -> Maybe<&2, List<&2, Maybe<&2, A>>>:
  match value:
    case Json.Arr{items}: elements(~A, ~decode, ambiguous_null, items)
    case _: None{}
