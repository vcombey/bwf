import Base
import ../../libs/json/Json.bend as Json

type Change<-table: String, -Row: Data> is Data:
  Insert{new: Row}
  Update{old: Row, new: Row}
  Delete{old: Row}

type Rows<-table: String, -Row: Data> is Type:
  Rows{decode: Json.Json -> Maybe<&2, Row>}

type Batch<-Changes: Data> is Type:
  Batch{tables: List<&2, String>, decode: List<&2, Json.Json> -> Maybe<&2, Changes>}

type Filter is Type:
  Filter{tables: List<&2, String>, should_refresh: List<&2, Json.Json> -> Bool}

type Policy is Type:
  Disabled{}
  Watch{page: Bool, filters: List<&1, Filter>}

def page_with(filters: List<&1, Filter>) -> Policy:
  Watch{True{}, filters}

def page() -> Policy:
  page_with([])

def region() -> Policy:
  Watch{False{}, []}

def project(-table: String, -Row: Data, rows: Rows<table, Row>, row: Json.Json) -> Maybe<&2, Row>:
  Rows{decode} = rows
  decode(row)

def decoded_row(-Row: Data, projection: Maybe<&2, Row>) -> Maybe<&2, Maybe<&2, Row>>:
  match projection:
    case Some{value}: Some{Some{value}}
    case None{}: None{}

def decode_row(~table: String, ~Row: Data, ~rows: Rows<table, Row>, field: Maybe<&2, Json.Json>) -> Maybe<&2, Maybe<&2, Row>>:
  match field:
    case Some{Json.Null{}}: Some{None{}}
    case Some{Json.Obj{fields}}: decoded_row(Row, project(table, Row, rows, Json.Obj{fields}))
    case _: None{}

def change_rows(-table: String, -Row: Data, op: Maybe<&2, Json.Json>, old: Maybe<&2, Row>, new: Maybe<&2, Row>) -> Maybe<&2, Change<table, Row>>:
  match op old new:
    case Some{Json.Str{"insert"}} None{} Some{after}: Some{Insert{after}}
    case Some{Json.Str{"update"}} Some{before} Some{after}: Some{Update{before, after}}
    case Some{Json.Str{"delete"}} Some{before} None{}: Some{Delete{before}}
    case _ _ _: None{}

def decode_change(~table: String, ~Row: Data, ~rows: Rows<table, Row>, +event: Json.Json) -> Maybe<&2, Change<table, Row>>:
  do Maybe<&2, Change<table, Row>>:
    before : Maybe<&2, Row> <- decode_row(~table, ~Row, ~rows, Json.field(event, "old"))
    after : Maybe<&2, Row> <- decode_row(~table, ~Row, ~rows, Json.field(event, "new"))
    change_rows(table, Row, Json.field(event, "op"), before, after)

def decode_changes(~table: String, ~Row: Data, ~rows: Rows<table, Row>, events: List<&2, Json.Json>) -> Maybe<&2, List<&2, Change<table, Row>>>:
  match events:
    case Nil{}: Some{[]}
    case event <> rest:
      do Maybe<&2, List<&2, Change<table, Row>>>:
        change : Change<table, Row> <- decode_change(~table, ~Row, ~rows, event)
        tail : List<&2, Change<table, Row>> <- decode_changes(~table, ~Row, ~rows, rest)
        return change <> tail

def touches(~table: String, ~Row: Data, ~Key: Data, ~relevant: Key -> Row -> Bool, +key: Key, change: Change<table, Row>) -> Bool:
  match change:
    case Insert{after}: relevant(key, after)
    case Update{before, after}: relevant(key, before) || relevant(key, after)
    case Delete{before}: relevant(key, before)

def any_change(~table: String, ~Row: Data, ~Key: Data, ~relevant: Key -> Row -> Bool, +key: Key, changes: List<&2, Change<table, Row>>) -> Bool:
  match changes:
    case Nil{}: False{}
    case change <> rest: touches(~table, ~Row, ~Key, ~relevant, key, change) || any_change(~table, ~Row, ~Key, ~relevant, key, rest)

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

def decode_group(~table: String, ~Row: Data, ~rows: Rows<table, Row>, group: List<&2, Json.Json> & List<&2, Json.Json>) -> Maybe<&2, List<&2, Change<table, Row>>>:
  (matching, _) = group
  decode_changes(~table, ~Row, ~rows, matching)

def changes(~table: String, ~Row: Data, ~rows: Rows<table, Row>) -> Batch<List<&2, Change<table, Row>>>:
  Batch{[table], events => decode_group(~table, ~Row, ~rows, table_events([table], events))}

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

def filter(~table: String, ~Row: Data, ~rows: Rows<table, Row>, should_refresh: List<&2, Change<table, Row>> -> Bool) -> Filter:
  filter_batch(~List<&2, Change<table, Row>>, changes(~table, ~Row, ~rows), should_refresh)

def run_group(group: List<&2, Json.Json> & List<&2, Json.Json>, should_refresh: List<&2, Json.Json> -> Bool, next: List<&2, Json.Json> -> Bool) -> Bool:
  (matching, other) = group
  should_refresh(matching) || next(other)

def changed(filters: List<&1, Filter>, events: List<&2, Json.Json>) -> Bool:
  match filters:
    case Nil{}: Bool.not(List.is_empty(&2, Json.Json, events))
    case Filter{tables, should_refresh} <> rest:
      run_group(table_events(tables, events), should_refresh, other => changed(rest, other))

def decide(payload: Result<&2, &2, String, Json.Json>, filters: List<&1, Filter>) -> Bool:
  match payload:
    case Done{Json.Arr{events}}: changed(filters, events)
    case _: True{}

def should_refresh(changes: String, filters: List<&1, Filter>) -> Bool:
  match filters:
    case Nil{}: True{}
    case rest: decide(Json.parse(changes), rest)
