import Base

type Column is Data:
  Column{label: String, oid: U32, relation: U32, attribute: U32}

def Rows() -> Data:
  List<&2, List<&2, Maybe<&2, String>>>

def Description() -> Data:
  Sigma<&2, &2, List<&2, U32>, _ => List<&2, Column>>

def open_connection() -> IO(Result<&1, &1, U32 & String, U32>):
  import "./libpq.c"

# Load local fixtures on the migration connection, with source diagnostics.
def load_fixtures(sql: String) -> IO(Result<&1, &1, U32 & String, Unit>):
  import "./libpq.c"

def query(sql: String) -> IO(Result<&1, &1, U32 & String, Rows>):
  import "./libpq.c"

def prepare(sql: String, types: List<&2, U32>, verbose: Bool) -> IO(Result<&1, &1, U32 & String, Description>):
  import "./libpq.c"

def prepared(parameters: List<&2, Maybe<&2, String>>) -> IO(Result<&1, &1, U32 & String, Rows>):
  import "./libpq.c"

# Multiple SQL statements are supported when parameters is empty.
def first_cell(sql: String, parameters: List<&2, Maybe<&2, String>>) -> IO(Result<&1, &1, U32 & String, String>):
  import "./libpq.c"
