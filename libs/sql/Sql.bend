import Base
import ../openapi/Formats.bend as Formats
import ../openapi/Url.bend as Url
import ../postgres_runtime/Postgres.bend as Pg
import ../json/Json.bend as Json
import ../json/CheckedJson.bend as CheckedJson
import ../http/Text.bend as Text

def Row() -> Data:
  List<&2, Maybe<&2, String>>

def Rows() -> Data:
  List<&2, Row>

def BwfRowPair(-A: Data, -B: Data) -> Data:
  Sigma<&2, &2, A, _ => B>

type Query<-P: Data, -R: Data> is Type:
  Query{sql: String, encode: P -> List<&2, Maybe<&2, String>>, decode: Row -> Result<&2, &2, String, R>}

def first(result: Result<&1, &1, U32 & String, List<&2, Rows>>) -> Result<&2, &2, String, Rows>:
  match result:
    case Fail{(code, message)}: Fail{message}
    case Done{rows <> Nil{}}: Done{rows}
    case Done{_}: Fail{"Expected one SQL result"}

def query(database: String, sql: String, params: List<&2, Maybe<&2, String>>) -> IO(Result<&2, &2, String, Rows>):
  do IO<Result<&2, &2, String, Rows>>:
    result : Result<&1, &1, U32 & String, List<&2, Rows>> <- Pg.transaction(database, [Pg.Statement{sql, params}])
    return first(result)

def checked_query(database: String, sql: String, params: List<&2, Maybe<&2, String>>, parameter_oids: List<&2, U32>, columns: List<&2, Pg.Column>, cardinality: Pg.Cardinality) -> IO(Result<&2, &2, String, Rows>):
  do IO<Result<&2, &2, String, Rows>>:
    result : Result<&1, &1, U32 & String, List<&2, Rows>> <- Pg.transaction_with_contract(database, [Pg.Statement{sql, params}], Some{Pg.Contract{parameter_oids, columns, cardinality}})
    return first(result)

def observed_query(database: String, sql: String, params: List<&2, Maybe<&2, String>>, reads: List<&2, String>, contract: Maybe<&2, Pg.Contract>) -> IO(Result<&2, &2, String, Rows>):
  do IO<Result<&2, &2, String, Rows>>:
    result : Result<&1, &1, U32 & String, List<&2, Rows>> <- Pg.transaction_with_contract(database, [Pg.Statement{sql, params}], contract)
    return first(result)

def checked_typed_query(database: String, sql: String, params: List<&2, Maybe<&2, String>>, contract: Pg.Contract) -> IO(Result<&2, &2, String, Rows>):
  do IO<Result<&2, &2, String, Rows>>:
    result : Result<&1, &1, U32 & String, List<&2, Rows>> <- Pg.transaction_with_contract(database, [Pg.Statement{sql, params}], Some{contract})
    return first(result)

# Distinct wrappers retain PostgreSQL precision and prevent mixing scalar kinds.
type Integer is Data:
  Integer{decimal: String}

type Decimal is Data:
  Decimal{decimal: String}

type Uuid is Data:
  Uuid{value: String, -proof: Url.Proof(Formats.bwf_uuid(value, 0))}

type Date is Data:
  Date{value: String}

type LocalTimestamp is Data:
  LocalTimestamp{value: String}

type Timestamp is Data:
  Timestamp{value: String}

type Id<-table: String> is Data:
  Id{value: String, -proof: Url.Proof(Formats.bwf_uuid(value, 0))}

def id_value(-table: String, id: Id<table>) -> String:
  Id{value, _} = id
  value

def checked_id(-table: String, value: String, proof: Maybe<&2, Url.Proof(Formats.bwf_uuid(value, 0))>) -> Result<&2, &2, String, Id<table>>:
  match proof:
    case Some{p}: Done{Id{value, p}}
    case None{}: Fail{"Invalid UUID"}

def make_id(-table: String, +value: String) -> Result<&2, &2, String, Id<table>>:
  checked_id(table, value, Url.witness(Formats.bwf_uuid(value, 0)))

# Keep the recursion in tail position even for multi-megabyte bytea values.
def hex_loop(text: String, valid: Bool) -> Bool:
  match text valid:
    case SNil{} True{}: True{}
    case SCon{a, SCon{b, rest}} True{}: hex_loop(rest, U32.is_lt(Text.hex_value(a), 16) && U32.is_lt(Text.hex_value(b), 16))
    case _ _: False{}

def hex_pairs(text: String) -> Bool:
  hex_loop(text, True{})

type Bytes is Data:
  Bytes{hex: String, -proof: Url.Proof(hex_pairs(hex))}

type Enum<-name: String> is Data:
  Enum{label: String}

def parsed(value: Result<&2, &2, String, Json.Json>) -> Bool:
  match value:
    case Done{_}: True{}
    case Fail{_}: False{}

type JsonText is Data:
  JsonText{value: String, -proof: Url.Proof(parsed(Json.parse(value)))}

def checked_json(value: String, proof: Maybe<&2, Url.Proof(parsed(Json.parse(value)))>) -> Result<&2, &2, String, JsonText>:
  match proof:
    case Some{p}: Done{JsonText{value, p}}
    case None{}: Fail{"Invalid PostgreSQL JSON"}

def json_text(+value: String) -> Result<&2, &2, String, JsonText>:
  checked_json(value, Url.witness(parsed(Json.parse(value))))

def json_parameter(value: Json.Json) -> Result<&2, &2, String, JsonText>:
  do Result<&2, &2, String, JsonText>:
    raw : String <- CheckedJson.render(value)
    json_text(raw)

def text_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, String>:
  match cell:
    case None{}: Fail{"Unexpected SQL NULL"}
    case Some{value}: Done{value}

def boolean_value(value: String) -> Result<&2, &2, String, Bool>:
  match value:
    case SCon{'t', SNil{}}: Done{True{}}
    case SCon{'f', SNil{}}: Done{False{}}
    case _: Fail{"Invalid PostgreSQL boolean"}

def boolean_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Bool>:
  do Result<&2, &2, String, Bool>:
    value : String <- text_cell(cell)
    boolean_value(value)

def bounded_integer(+value: String, low: String, high: String) -> Result<&2, &2, String, Integer>:
  Text.choose(Result<&2, &2, String, Integer>, Url.integer(value) && Url.integer_le(low, value) && Url.integer_le(value, high),
    Done{Integer{value}}, Fail{"Invalid PostgreSQL integer"})

def integer_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Integer>:
  do Result<&2, &2, String, Integer>:
    value : String <- text_cell(cell)
    bounded_integer(value, "-9223372036854775808", "9223372036854775807")

def int4_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Integer>:
  do Result<&2, &2, String, Integer>:
    value : String <- text_cell(cell)
    bounded_integer(value, "-2147483648", "2147483647")

def int2_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Integer>:
  do Result<&2, &2, String, Integer>:
    value : String <- text_cell(cell)
    bounded_integer(value, "-32768", "32767")

def valid_decimal(+value: String) -> Bool:
  Json.number_valid(value, 0) || List.contains(~String, ~String.eq, ["NaN", "Infinity", "-Infinity"], value)

def decimal_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Decimal>:
  do Result<&2, &2, String, Decimal>:
    +value : String <- text_cell(cell)
    Text.choose(Result<&2, &2, String, Decimal>, valid_decimal(value), Done{Decimal{value}}, Fail{"Invalid PostgreSQL decimal"})

def checked_uuid(value: String, proof: Maybe<&2, Url.Proof(Formats.bwf_uuid(value, 0))>) -> Result<&2, &2, String, Uuid>:
  match proof:
    case Some{p}: Done{Uuid{value, p}}
    case None{}: Fail{"Invalid UUID"}

def uuid_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Uuid>:
  do Result<&2, &2, String, Uuid>:
    +value : String <- text_cell(cell)
    checked_uuid(value, Url.witness(Formats.bwf_uuid(value, 0)))

def infinite(+value: String) -> Bool:
  String.eq(value, "infinity") || String.eq(value, "-infinity")

# Accept the ISO spellings used by libpq and PostgreSQL JSON notifications.
def date_parts(parts: List<&2, String>, +bc: Bool) -> Bool:
  match parts:
    case [+y, +m, +d]:
      +year = Formats.bwf_number(y)
      +month = Formats.bwf_number(m)
      +day = Formats.bwf_number(d)
      Nat.is_ge(String.length(y), 4n) && U32.is_gt(year, 0) && U32.is_le(year, Text.choose(U32, bc, 4713, 5874897)) &&
        Formats.bwf_two(m, 12) && U32.is_gt(month, 0) && Formats.bwf_two(d, Formats.bwf_month_days(month,
          Text.choose(U32, bc, U32.sub(year, 1), year))) && U32.is_gt(day, 0)
    case _: False{}

def zone(parts: List<&2, String>, zoned: Bool) -> Bool:
  match parts zoned:
    case [clock] False{}: Formats.bwf_fraction(String.split(clock, '.'))
    case [+clock] True{}: String.ends_with(clock, "Z") &&
      Formats.bwf_fraction(String.split(String.take(clock, Nat.sub(String.length(clock), 1n)), '.'))
    case [clock, +offset] True{}:
      Formats.bwf_fraction(String.split(clock, '.')) &&
        (Formats.bwf_two(offset, 15) || (Formats.bwf_offset(String.split(offset, ':')) && Formats.bwf_two(String.take(offset, 2n), 15)))
    case _ _: False{}

def temporal(parts: List<&2, String>, date: Bool, zoned: Bool, +bc: Bool) -> Bool:
  match parts date:
    case [day] True{}: date_parts(String.split(day, '-'), bc)
    case [day, time] False{}:
      date_parts(String.split(day, '-'), bc) && zone(String.split(String.join(String.split(time, '-'), "+"), '+'), zoned)
    case _ _: False{}

def valid_time(+value: String, date: Bool, zoned: Bool) -> Bool:
  +bc = String.ends_with(value, " BC")
  raw = String.take(value, Nat.sub(String.length(value), Text.choose(Nat, bc, 3n, 0n)))
  infinite(value) || temporal(String.split(String.join(String.split(raw, 'T'), " "), ' '), date, zoned, bc)

def date_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Date>:
  do Result<&2, &2, String, Date>:
    +value : String <- text_cell(cell)
    Text.choose(Result<&2, &2, String, Date>, valid_time(value, True{}, False{}), Done{Date{value}}, Fail{"Invalid PostgreSQL date"})

def local_timestamp_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, LocalTimestamp>:
  do Result<&2, &2, String, LocalTimestamp>:
    +value : String <- text_cell(cell)
    Text.choose(Result<&2, &2, String, LocalTimestamp>, valid_time(value, False{}, False{}),
      Done{LocalTimestamp{value}}, Fail{"Invalid PostgreSQL timestamp"})

def timestamp_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Timestamp>:
  do Result<&2, &2, String, Timestamp>:
    +value : String <- text_cell(cell)
    Text.choose(Result<&2, &2, String, Timestamp>, valid_time(value, False{}, True{}),
      Done{Timestamp{value}}, Fail{"Invalid PostgreSQL timestamp with time zone"})

def id_cell(-table: String, cell: Maybe<&2, String>) -> Result<&2, &2, String, Id<table>>:
  do Result<&2, &2, String, Id<table>>:
    value : String <- text_cell(cell)
    make_id(table, value)

def enum_cell(-name: String, cell: Maybe<&2, String>) -> Result<&2, &2, String, Enum<name>>:
  do Result<&2, &2, String, Enum<name>>:
    value : String <- text_cell(cell)
    return Enum{value}

def checked_bytes(value: String, proof: Maybe<&2, Url.Proof(hex_pairs(value))>) -> Result<&2, &2, String, Bytes>:
  match proof:
    case Some{p}: Done{Bytes{value, p}}
    case None{}: Fail{"Invalid hexadecimal PostgreSQL bytea"}

def bytes_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Bytes>:
  match cell:
    case Some{SCon{'\\', SCon{'x', +hex}}}: checked_bytes(hex, Url.witness(hex_pairs(hex)))
    case _: Fail{"Expected hexadecimal PostgreSQL bytea"}

def json_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Json.Json>:
  do Result<&2, &2, String, Json.Json>:
    value : String <- text_cell(cell)
    Json.parse(value)

def array_items(value: Json.Json) -> Result<&2, &2, String, List<&2, Json.Json>>:
  match value:
    case Json.Arr{items}: Done{items}
    case _: Fail{"Invalid PostgreSQL array result"}

def array_escape(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{'\\', tail}: "\\\\" ++ array_escape(tail)
    case SCon{'"', tail}: "\\\"" ++ array_escape(tail)
    case SCon{c, tail}: SCon{c, array_escape(tail)}

def array_element(value: Maybe<&2, String>) -> String:
  match value:
    case None{}: "NULL"
    case Some{text}: "\"" ++ array_escape(text) ++ "\""

def array_join(items: List<&2, Maybe<&2, String>>) -> String:
  match items:
    case Nil{}: ""
    case item <> Nil{}: array_element(item)
    case item <> rest: array_element(item) ++ "," ++ array_join(rest)

def Outcome(-R: Data) -> Data:
  Result<&2, &2, String, R>

# Keep Outcome source-compatible. Only explicitly recognized diagnostics
# acquire a category. Application errors and custom codecs can also fail.
type DatabaseError is Data:
  NotNullViolation{}
  ForeignKeyViolation{}
  UniqueViolation{}
  CheckViolation{}
  ExclusionViolation{}
  SerializationFailure{}
  DeadlockDetected{}
  QueryCancelled{}
  ConnectionFailure{}
  ResultMismatch{}
  OtherError{detail: String}

type Diagnostic is Data:
  Diagnostic{message: String, kind: DatabaseError}

def lookup_error(+detail: String, codes: List<&2, Diagnostic>) -> DatabaseError:
  match codes:
    case Nil{}: OtherError{detail}
    case Diagnostic{message, kind} <> more:
      Text.choose(DatabaseError, String.eq(message, detail), kind, lookup_error(detail, more))

def classify(detail: String) -> DatabaseError:
  lookup_error(detail, [
    Diagnostic{"SQLSTATE 23502", NotNullViolation{}},
    Diagnostic{"SQLSTATE 23503", ForeignKeyViolation{}},
    Diagnostic{"SQLSTATE 23505", UniqueViolation{}},
    Diagnostic{"SQLSTATE 23514", CheckViolation{}},
    Diagnostic{"SQLSTATE 23P01", ExclusionViolation{}},
    Diagnostic{"SQLSTATE 40001", SerializationFailure{}},
    Diagnostic{"SQLSTATE 40P01", DeadlockDetected{}},
    Diagnostic{"SQLSTATE 57014", QueryCancelled{}},
    Diagnostic{"PostgreSQL query cancelled", QueryCancelled{}},
    Diagnostic{"PostgreSQL connection failed", ConnectionFailure{}},
    Diagnostic{"PostgreSQL connection lost or protocol interrupted", ConnectionFailure{}},
    Diagnostic{"PostgreSQL transaction lost", ConnectionFailure{}},
    Diagnostic{"SQL result column count changed", ResultMismatch{}},
    Diagnostic{"SQL row count mismatch", ResultMismatch{}},
    Diagnostic{"SQL result column name or type changed", ResultMismatch{}},
    Diagnostic{"Unexpected SQL NULL", ResultMismatch{}},
    Diagnostic{"Unexpected SQL NULL array element", ResultMismatch{}},
    Diagnostic{"Expected a one-dimensional PostgreSQL array", ResultMismatch{}}])

def classified(-R: Data, result: Outcome(R)) -> Result<&2, &2, DatabaseError, R>:
  match result:
    case Fail{error}: Fail{classify(error)}
    case Done{value}: Done{value}

def application_query(sql: String, params: List<&2, Maybe<&2, String>>, reads: List<&2, String>, contract: Maybe<&2, Pg.Contract>) -> IO(Outcome(Rows)):
  do IO<Outcome(Rows)>:
    reply : Pg.Reply <- Pg.pool_native(11, 0, 1, "",
      Pg.native_requests([Pg.Request{Pg.Statement{sql, params}, contract}]))
    return first(Pg.tables(reply))

def application_typed_query(sql: String, params: List<&2, Maybe<&2, String>>, contract: Pg.Contract) -> IO(Outcome(Rows)):
  application_query(sql, params, [], Some{contract})

type Pool is Data:
  Pool{handle: U32}

type Connection is Data:
  Connection{handle: U32}

type Session<-R: Data> is Type:
  Session{run: Connection -> IO(Outcome(R))}

type Statement<-R: Data> is Type:
  Statement{request: Pg.Request, decode: Rows -> Outcome(R)}

type Pipeline<-R: Data> is Type:
  Pipeline{requests: List<&2, Pg.Request>, decode: Pg.Tables -> Outcome(BwfRowPair(R, Pg.Tables))}

def Session.run(-R: Data, action: Session<R>, connection: Connection) -> IO(Outcome(R)):
  Session{invoke} = action
  invoke(connection)

def Session.pure(-R: Data, value: R) -> Session<R>:
  Session{_ => do IO<Outcome(R)>: return Done{value}}

def Session.next(-A: Data, -B: Data, next: A -> Session<B>, connection: Connection, result: Outcome(A)) -> IO(Outcome(B)):
  match result:
    case Fail{error}:
      do IO<Outcome(B)>:
        return Fail{error}
    case Done{value}: Session.run(B, next(value), connection)

def Session.bind(-A: Data, -B: Data, step: Session<A>, next: A -> Session<B>) -> Session<B>:
  Session{+connection => IO.bind(Outcome(A), Outcome(B), Session.run(A, step, connection), Session.next(A, B, next, connection))}

def Session.fail(-R: Data, error: String) -> Session<R>:
  Session{_ => do IO<Outcome(R)>: return Fail{error}}

def Session.connection() -> Session<Connection>:
  Session{connection => do IO<Outcome(Connection)>: return Done{connection}}

def Session.lift(-R: Data, operation: IO(R)) -> Session<R>:
  Session{_ => IO.bind(R, Outcome(R), operation, value => do IO<Outcome(R)>: return Done{value})}

def finish_pool(-R: Data, result: Outcome(R), closed: Outcome(Unit)) -> Outcome(R):
  match result closed:
    case Fail{error} _: Fail{error}
    case Done{_} Fail{error}: Fail{error}
    case Done{value} Done{_}: Done{value}

def unit_reply(reply: Pg.Reply) -> Outcome(Unit):
  match reply:
    case Fail{(_, error)}: Fail{error}
    case Done{_}: Done{Unit{}}

def finish_transaction(-R: Data, +handle: U32, result: Outcome(R)) -> IO(Outcome(R)):
  match result:
    case Fail{error}:
      do IO<Outcome(R)>:
        _ : Pg.Reply <- Pg.pool_native(3, handle, 0, "", [])
        return Fail{error}
    case Done{value}:
      do IO<Outcome(R)>:
        reply : Pg.Reply <- Pg.pool_native(3, handle, 1, "", [])
        return finish_pool(R, Done{value}, unit_reply(reply))

def run_transaction(-R: Data, action: Session<R>, acquired: Pg.Reply) -> IO(Outcome(R)):
  match acquired:
    case Fail{(_, error)}:
      do IO<Outcome(R)>:
        return Fail{error}
    case Done{(+handle, _)}:
      do IO<Outcome(R)>:
        result : Outcome(R) <- Session.run(R, action, Connection{handle})
        finish_transaction(R, handle, result)

def transaction(-R: Data, pool: Pool, action: Session<R>) -> IO(Outcome(R)):
  Pool{handle} = pool
  IO.bind(Pg.Reply, Outcome(R), Pg.pool_native(2, handle, 0, "", []), run_transaction(R, action))

def application_transaction(-R: Data, action: Session<R>) -> IO(Outcome(R)):
  IO.bind(Pg.Reply, Outcome(R), Pg.pool_native(12, 0, 0, "", []), run_transaction(R, action))

def savepoint_outcome(-R: Data, result: Outcome(R), reply: Pg.Reply) -> Outcome(Outcome(R)):
  match reply:
    case Fail{(_, error)}: Fail{error}
    case Done{(0, _)}: Done{result}
    case Done{_}: Done{Fail{"PostgreSQL nested transaction already failed"}}

def end_savepoint(-R: Data, handle: U32, commit: U32, result: Outcome(R)) -> IO(Outcome(Outcome(R))):
  do IO<Outcome(Outcome(R))>:
    reply : Pg.Reply <- Pg.pool_native(9, handle, commit, "", [])
    return savepoint_outcome(R, result, reply)

def finish_savepoint(-R: Data, handle: U32, result: Outcome(R)) -> IO(Outcome(Outcome(R))):
  match result:
    case Fail{error}: end_savepoint(R, handle, 0, Fail{error})
    case Done{value}: end_savepoint(R, handle, 1, Done{value})

def run_savepoint(-R: Data, action: Session<R>, started: Pg.Reply) -> IO(Outcome(Outcome(R))):
  match started:
    case Fail{(_, error)}:
      do IO<Outcome(Outcome(R))>:
        return Fail{error}
    case Done{(+handle, _)}:
      do IO<Outcome(Outcome(R))>:
        result : Outcome(R) <- Session.run(R, action, Connection{handle})
        finish_savepoint(R, handle, result)

def open_savepoint(-R: Data, action: Session<R>, connection: Connection) -> IO(Outcome(Outcome(R))):
  Connection{handle} = connection
  IO.bind(Pg.Reply, Outcome(Outcome(R)), Pg.pool_native(8, handle, 0, "", []), run_savepoint(R, action))

def Session.attempt(-R: Data, action: Session<R>) -> Session<Outcome(R)>:
  Session{connection => open_savepoint(R, action, connection)}

def flatten_savepoint(-R: Data, result: Outcome(Outcome(R))) -> Outcome(R):
  match result:
    case Fail{error}: Fail{error}
    case Done{inner}: inner

def nested_transaction_on(-R: Data, action: Session<R>, connection: Connection) -> IO(Outcome(R)):
  do IO<Outcome(R)>:
    result : Outcome(Outcome(R)) <- open_savepoint(R, action, connection)
    return flatten_savepoint(R, result)

def Session.transaction(-R: Data, action: Session<R>) -> Session<R>:
  Session{connection => nested_transaction_on(R, action, connection)}

def decode_statement(-R: Data, decode: Rows -> Outcome(R), result: Outcome(Rows)) -> Outcome(R):
  match result:
    case Fail{error}: Fail{error}
    case Done{rows}: decode(rows)

def execute_on(-R: Data, request: Pg.Request, decode: Rows -> Outcome(R), connection: Connection) -> IO(Outcome(R)):
  Connection{handle} = connection
  do IO<Outcome(R)>:
    reply : Pg.Reply <- Pg.pool_native(4, handle, 0, "", Pg.native_requests([request]))
    return decode_statement(R, decode, first(Pg.tables(reply)))

def execute(-R: Data, statement: Statement<R>) -> Session<R>:
  Statement{request, decode} = statement
  Session{connection => execute_on(R, request, decode, connection)}

def run(-R: Data, pool: Pool, statement: Statement<R>) -> IO(Outcome(R)):
  transaction(R, pool, execute(R, statement))

def match_pool(reply: Pg.Reply) -> Outcome(Pool):
  match reply:
    case Fail{(_, error)}: Fail{error}
    case Done{(handle, _)}: Done{Pool{handle}}

def open_pool(database: String, size: U32) -> IO(Outcome(Pool)):
  do IO<Outcome(Pool)>:
    reply : Pg.Reply <- Pg.pool_native(0, 0, size, database, [])
    return match_pool(reply)

def close_pool(pool: Pool) -> IO(Outcome(Unit)):
  Pool{handle} = pool
  do IO<Outcome(Unit)>:
    reply : Pg.Reply <- Pg.pool_native(1, handle, 0, "", [])
    return unit_reply(reply)

def using_pool(-R: Data, use: @+pool: Pool -> IO(Outcome(R)), opened: Outcome(Pool)) -> IO(Outcome(R)):
  match opened:
    case Fail{error}:
      do IO<Outcome(R)>:
        return Fail{error}
    case Done{+pool}:
      do IO<Outcome(R)>:
        result : Outcome(R) <- use(pool)
        closed : Outcome(Unit) <- close_pool(pool)
        return finish_pool(R, result, closed)

def with_pool(-R: Data, database: String, size: U32, use: @+pool: Pool -> IO(Outcome(R))) -> IO(Outcome(R)):
  IO.bind(Outcome(Pool), Outcome(R), open_pool(database, size), using_pool(R, use))

# Install one database pool for the lifetime of the application callback.
def with_application_pool(-R: Data, database: String, size: U32, use: @+pool: Pool -> IO(Outcome(R))) -> IO(Outcome(R)):
  do IO<Outcome(R)>:
    reply : Pg.Reply <- Pg.pool_native(10, 0, size, database, [])
    using_pool(R, use, match_pool(reply))

def cancel(connection: Connection) -> IO(Outcome(Unit)):
  Connection{handle} = connection
  do IO<Outcome(Unit)>:
    reply : Pg.Reply <- Pg.pool_native(6, handle, 0, "", [])
    return unit_reply(reply)

def pipeline_decode(-R: Data, decode: Rows -> Outcome(R), tables: Pg.Tables) -> Outcome(BwfRowPair(R, Pg.Tables)):
  match tables:
    case Nil{}: Fail{"Missing SQL pipeline result"}
    case rows <> rest:
      do Result<&2, &2, String, BwfRowPair(R, Pg.Tables)>:
        value : R <- decode(rows)
        return (value, rest)

def pipeline_statement(-R: Data, statement: Statement<R>) -> Pipeline<R>:
  Statement{request, decode} = statement
  Pipeline{[request], pipeline_decode(R, decode)}

def pipeline_pair_result(-A: Data, -B: Data, a: A, right_result: BwfRowPair(B, Pg.Tables)) -> BwfRowPair(BwfRowPair(A, B), Pg.Tables):
  (b, rest) = right_result
  ((a, b), rest)

def pipeline_pair_right(-A: Data, -B: Data, left_result: BwfRowPair(A, Pg.Tables), right: Pg.Tables -> Outcome(BwfRowPair(B, Pg.Tables))) -> Outcome(BwfRowPair(BwfRowPair(A, B), Pg.Tables)):
  (a, remaining) = left_result
  do Result<&2, &2, String, BwfRowPair(BwfRowPair(A, B), Pg.Tables)>:
    right_result : BwfRowPair(B, Pg.Tables) <- right(remaining)
    return pipeline_pair_result(A, B, a, right_result)

def pipeline_pair_decode(-A: Data, -B: Data, left: Pg.Tables -> Outcome(BwfRowPair(A, Pg.Tables)), right: Pg.Tables -> Outcome(BwfRowPair(B, Pg.Tables)), tables: Pg.Tables) -> Outcome(BwfRowPair(BwfRowPair(A, B), Pg.Tables)):
  do Result<&2, &2, String, BwfRowPair(BwfRowPair(A, B), Pg.Tables)>:
    left_result : BwfRowPair(A, Pg.Tables) <- left(tables)
    pipeline_pair_right(A, B, left_result, right)

def pipeline_pair(-A: Data, -B: Data, left: Pipeline<A>, right: Pipeline<B>) -> Pipeline<BwfRowPair(A, B)>:
  Pipeline{first_requests, first_decode} = left
  Pipeline{next_requests, next_decode} = right
  Pipeline{List.append(&2, Pg.Request, first_requests, next_requests), pipeline_pair_decode(A, B, first_decode, next_decode)}

def pipeline_end(-R: Data, result: Outcome(BwfRowPair(R, Pg.Tables))) -> Outcome(R):
  match result:
    case Fail{error}: Fail{error}
    case Done{(value, Nil{})}: Done{value}
    case Done{_}: Fail{"Unexpected extra SQL pipeline result"}

def pipeline_outcome(-R: Data, decode: Pg.Tables -> Outcome(BwfRowPair(R, Pg.Tables)), reply: Pg.Reply) -> Outcome(R):
  match reply:
    case Fail{(_, error)}: Fail{error}
    case Done{(_, tables)}: pipeline_end(R, decode(tables))

def pipeline_on(-R: Data, requests: List<&2, Pg.Request>, decode: Pg.Tables -> Outcome(BwfRowPair(R, Pg.Tables)), connection: Connection) -> IO(Outcome(R)):
  Connection{handle} = connection
  do IO<Outcome(R)>:
    reply : Pg.Reply <- Pg.pool_native(5, handle, 0, "", Pg.native_requests(requests))
    return pipeline_outcome(R, decode, reply)

def pipeline(-R: Data, queries: Pipeline<R>) -> Session<R>:
  Pipeline{requests, decode} = queries
  Session{connection => pipeline_on(R, requests, decode, connection)}
