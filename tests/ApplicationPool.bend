import Base
import bend-web-framework@0.1.2.0/Postgres.bend as Pg
import bend-web-framework@0.1.2.0/Session.bend as Session
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text

def backend_id() -> IO(Sql.Outcome(Sql.Integer)):
  do IO<Sql.Outcome(Sql.Integer)>:
    pid <- sql """SELECT COALESCE(pg_backend_pid(), 0)::int4"""
    return pid

def transaction_backend() -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    pid <- sql """SELECT COALESCE(pg_backend_pid(), 0)::int4"""
    return pid

def same_backend(first: Sql.Outcome(Sql.Integer), second: Sql.Outcome(Sql.Integer)) -> Sql.Outcome(Unit):
  match first second:
    case Done{Sql.Integer{a}} Done{Sql.Integer{b}}:
      Text.choose(Sql.Outcome(Unit), String.eq(a, b), Done{Unit{}}, Fail{"Implicit SQL opened another connection"})
    case Fail{error} _: Fail{error}
    case _ Fail{error}: Fail{error}

def other_backend(database: String) -> IO(Sql.Outcome(Sql.Integer)):
  do IO<Sql.Outcome(Sql.Integer)>:
    pid <- sql(database) """SELECT COALESCE(pg_backend_pid(), 0)::int4"""
    return pid

def verify_selection(other: Sql.Outcome(Sql.Integer), reused: Sql.Outcome(Unit)) -> Sql.Outcome(Unit):
  match other:
    case Fail{_}: reused
    case Done{_}: Fail{"Explicit SQL used the wrong database"}

def raw_backend(rows: Sql.Outcome(Sql.Rows)) -> Sql.Outcome(Sql.Integer):
  match rows:
    case Done{[[Some{pid}]]}: Done{Sql.Integer{pid}}
    case Fail{error}: Fail{error}
    case _: Fail{"No PostgreSQL backend ID"}

def rolled_back(write: Sql.Outcome(Sql.Rows), lookup: Sql.Outcome(Maybe<&2, Sql.Id<"users">>)) -> Sql.Outcome(Unit):
  match write lookup:
    case Fail{+message} Done{None{}}:
      Text.choose(Sql.Outcome(Unit), String.eq(message, "SQL result column name or type changed"), Done{Unit{}}, Fail{message})
    case _ _: Fail{"Pooled write escaped its failed result contract"}

def check_rollback(db: String) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    +email : String <- Session.random_token(16n)
    write : Sql.Outcome(Sql.Rows) <- Sql.checked_query(db,
      "INSERT INTO users (email, password_hash) VALUES ($1, 'unused') RETURNING id",
      [Some{email}], [25], [Pg.Column{"id", 16, False{}}], Pg.Optional{})
    lookup <- sql """SELECT id FROM users WHERE email = ${email}"""
    return rolled_back(write, lookup)

def check_connections(+db: String) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    +first : Sql.Outcome(Sql.Integer) <- backend_id()
    pending : Chan(Sql.Outcome(Sql.Rows)) <- IO.fork(Sql.Outcome(Sql.Rows), Sql.query(db, "SELECT pg_backend_pid() FROM pg_sleep(0.2)", []))
    IO.sleep(30)
    second : Sql.Outcome(Sql.Integer) <- Sql.application_transaction(Sql.Integer, transaction_backend())
    raw : Sql.Outcome(Sql.Rows) <- IO.join(Sql.Outcome(Sql.Rows), pending)
    return do Result<&2, &2, String, Unit>:
      _ : Unit <- same_backend(first, raw_backend(raw))
      same_backend(first, second)

def pooled_queries(+db: String) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    reuse : Sql.Outcome(Unit) <- check_connections(db)
    rollback : Sql.Outcome(Unit) <- check_rollback(db)
    other : Sql.Outcome(Sql.Integer) <- other_backend("host=/nonexistent-bwf-socket connect_timeout=1 dbname=postgres")
    return do Result<&2, &2, String, Unit>:
      _ : Unit <- rollback
      verify_selection(other, reuse)

def verify_pool(result: Sql.Outcome(Unit), closed: Sql.Outcome(Sql.Integer)) -> IO(Unit):
  match result closed:
    case Done{_} Fail{+message}:
      Text.choose(IO(Unit), String.eq(message, "SQL requires an open application database pool"),
        IO.print("PASS implicit SQL reuses the PostgreSQL backend and releases the application pool"), IO.die(Unit, 1, message))
    case Fail{error} _: IO.die(Unit, 1, error)
    case _ _: IO.die(Unit, 1, "Implicit SQL unexpectedly found a pool after close")

def main() -> IO(Unit):
  do IO<Unit>:
    +db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    pooled : Sql.Outcome(Unit) <- Sql.with_application_pool(Unit, db, 1, _ => pooled_queries(db))
    closed : Sql.Outcome(Sql.Integer) <- backend_id()
    verify_pool(pooled, closed)
