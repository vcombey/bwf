import Base

type Statement is Data:
  Statement{sql: String, params: List<&2, Maybe<&2, String>>}
  Observed{sql: String, params: List<&2, Maybe<&2, String>>, reads: List<&2, String>}

type Column is Data:
  Column{name: String, oid: U32, nullable: Bool}
  ArrayColumn{name: String, oid: U32, nullable: Bool}
  NamedColumn{name: String, sql_type: String, nullable: Bool}
  NamedArrayColumn{name: String, sql_type: String, nullable: Bool}

type Cardinality is Data:
  Many{}
  Optional{}
  One{}
  Affected{}

type Contract is Data:
  Contract{parameter_oids: List<&2, U32>, columns: List<&2, Column>, cardinality: Cardinality}
  NamedContract{parameter_oids: List<&2, U32>, columns: List<&2, Column>, cardinality: Cardinality, parameter_types: List<&2, Maybe<&2, String>>}

type NativeColumn is Data:
  NativeColumn{name: String, oid: U32, nullable: Bool, is_array: Bool, type_name: String}

def native_column(column: Column) -> NativeColumn:
  match column:
    case Column{name, oid, nullable}: NativeColumn{name, oid, nullable, False{}, ""}
    case ArrayColumn{name, oid, nullable}: NativeColumn{name, oid, nullable, True{}, ""}
    case NamedColumn{name, sql_type, nullable}: NativeColumn{name, 0, nullable, False{}, sql_type}
    case NamedArrayColumn{name, sql_type, nullable}: NativeColumn{name, 0, nullable, True{}, sql_type}

def native_columns(columns: List<&2, Column>) -> List<&2, NativeColumn>:
  match columns:
    case Nil{}: []
    case column <> next: native_column(column) <> native_columns(next)

def native_cardinality(mode: Cardinality) -> U32:
  # Match the scalar ABI in effs/transaction.c.
  match mode:
    case Many{}: 0
    case Optional{}: 1
    case One{}: 2
    case Affected{}: 3

type Request is Data:
  Request{statement: Statement, contract: Maybe<&2, Contract>}

# Keep this representation flat for Bend's native effect ABI.
type NativeRequest is Data:
  NativeRequest{sql: String, params: List<&2, Maybe<&2, String>>, checked: U32, parameter_oids: List<&2, U32>, columns: List<&2, NativeColumn>, cardinality: U32, parameter_types: List<&2, Maybe<&2, String>>, reads: List<&2, String>}

def describe_request(sql: String, params: List<&2, Maybe<&2, String>>, contract: Maybe<&2, Contract>, reads: List<&2, String>) -> NativeRequest:
  match contract:
    case None{}: NativeRequest{sql, params, 0, [], [], 0, [], reads}
    case Some{Contract{oids, columns, mode}}:
      NativeRequest{sql, params, 1, oids, native_columns(columns), native_cardinality(mode), [], reads}
    case Some{NamedContract{oids, columns, mode, types}}:
      NativeRequest{sql, params, 1, oids, native_columns(columns), native_cardinality(mode), types, reads}

def native_request(statement: Statement, contract: Maybe<&2, Contract>) -> NativeRequest:
  match statement:
    case Statement{sql, params}: describe_request(sql, params, contract, ["*"])
    case Observed{sql, params, reads}: describe_request(sql, params, contract, reads)

def native_requests(requests: List<&2, Request>) -> List<&2, NativeRequest>:
  match requests:
    case Nil{}: []
    case Request{statement, contract} <> rest:
      native_request(statement, contract) <> native_requests(rest)

def requests_with_contract(statements: List<&2, Statement>, +contract: Maybe<&2, Contract>) -> List<&2, Request>:
  match statements:
    case Nil{}: []
    case statement <> rest: Request{statement, contract} <> requests_with_contract(rest, contract)

def Tables() -> Data:
  List<&2, List<&2, List<&2, Maybe<&2, String>>>>

def Reply() -> Type:
  Result<&1, &1, U32 & String, U32 & Tables>

# Operation numbers match BwfOperation in effs/transaction.c.
def pool_native(operation: U32, handle: U32, option: U32, database: String, requests: List<&2, NativeRequest>) -> IO(Reply):
  import "./effs/transaction.c"
  import "./effs/transaction.js"

def tables(reply: Reply) -> Result<&1, &1, U32 & String, Tables>:
  match reply:
    case Fail{error}: Fail{error}
    case Done{(_, rows)}: Done{rows}

def checked_batch(contract: Maybe<&2, Contract>) -> U32:
  match contract:
    case Some{_}: 1
    case None{}: 0

def transaction_with_contract(database: String, statements: List<&2, Statement>, +contract: Maybe<&2, Contract>) -> IO(Result<&1, &1, U32 & String, Tables>):
  do IO<Result<&1, &1, U32 & String, Tables>>:
    reply : Reply <- pool_native(7, 0, checked_batch(contract), database, native_requests(requests_with_contract(statements, contract)))
    return tables(reply)

# Every batch owns one connection and transaction; parameters never enter SQL text.
def transaction(database: String, statements: List<&2, Statement>) -> IO(Result<&1, &1, U32 & String, Tables>):
  transaction_with_contract(database, statements, None{})
