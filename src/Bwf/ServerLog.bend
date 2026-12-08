import Base
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# The host associates these operations with the current HTTP worker.
def server_log(operation: U32, number: U32, quoted: String) -> IO(U32):
  import "./effs/server_log.c"
  import "./effs/server_log.js"

def record(operation: U32, number: U32, quoted: String) -> IO(Unit):
  do IO<Unit>:
    ignored : U32 <- server_log(operation, number, quoted)
    return Unit{}

def listening(port: U32) -> IO(Unit):
  record(0, port, "")

def begin(method: String) -> IO(Unit):
  record(1, 0, method)

def route(pattern: String) -> IO(Unit):
  record(2, 0, Json.quote(pattern))

def failure(kind: String) -> IO(Unit):
  record(3, 0, Json.quote(kind))

# Unrecognized diagnostics can contain application data. Emit a known category.
def database_failure(detail: String, fallback: String) -> IO(Unit):
  categories : List<&2, Text.Field> = [Text.Field{"PostgreSQL connection failed", "db.connection_failed"},
    Text.Field{"PostgreSQL connection lost or protocol interrupted", "db.connection_lost"},
    Text.Field{"Could not begin PostgreSQL transaction", "db.transaction_begin_failed"},
    Text.Field{"PostgreSQL statement failed", "db.statement_failed"},
    Text.Field{"PostgreSQL query cancelled", "db.query_cancelled"}]
  failure(Text.value_or(Text.lookup(categories, detail), fallback))

def completed(status: U32) -> IO(Unit):
  record(4, status, "")

def interrupted() -> IO(Unit):
  record(5, 0, "")
