import Base
import ../postgres_runtime/Postgres.bend as Pg

def Row() -> Data:
  List<&2, Maybe<&2, String>>

def Rows() -> Data:
  List<&2, Row>

type Query<-P: Data, -R: Data> is Type:
  Query{sql: String, encode: P -> List<&2, Maybe<&2, String>>, decode: Row -> Result<&2, &2, String, R>}

def decode_rows(~R: Data, ~decode: Row -> Result<&2, &2, String, R>, rows: Rows) -> Result<&2, &2, String, List<&2, R>>:
  match rows:
    case Nil{}: Done{[]}
    case h <> t:
      do Result<&2, &2, String, List<&2, R>>:
        value : R <- decode(h)
        rest : List<&2, R> <- decode_rows(~R, ~decode, t)
        return value <> rest

def first(result: Result<&1, &1, U32 & String, List<&2, Rows>>) -> Result<&2, &2, String, Rows>:
  match result:
    case Fail{(code, message)}: Fail{message}
    case Done{rows <> Nil{}}: Done{rows}
    case Done{_}: Fail{"Expected one SQL result"}

def query(database: String, sql: String, params: List<&2, Maybe<&2, String>>) -> IO(Result<&2, &2, String, Rows>):
  do IO<Result<&2, &2, String, Rows>>:
    result : Result<&1, &1, U32 & String, List<&2, Rows>> <- Pg.transaction(database, [Pg.Statement{sql, params}])
    return first(result)

# Distinct wrappers retain PostgreSQL precision and prevent mixing scalar kinds.
type Integer is Data:
  Integer{decimal: String}

type Decimal is Data:
  Decimal{decimal: String}

type Uuid is Data:
  Uuid{value: String}

type Timestamp is Data:
  Timestamp{value: String}

type Id<-table: String> is Data:
  Id{value: String}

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

def integer_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Integer>:
  do Result<&2, &2, String, Integer>:
    value : String <- text_cell(cell)
    return Integer{value}

def decimal_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Decimal>:
  do Result<&2, &2, String, Decimal>:
    value : String <- text_cell(cell)
    return Decimal{value}

def uuid_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Uuid>:
  do Result<&2, &2, String, Uuid>:
    value : String <- text_cell(cell)
    return Uuid{value}

def timestamp_cell(cell: Maybe<&2, String>) -> Result<&2, &2, String, Timestamp>:
  do Result<&2, &2, String, Timestamp>:
    value : String <- text_cell(cell)
    return Timestamp{value}
