import Base
import bend-web-framework@0.1.1.0/Sql.bend as Sql

def insert_value(value: Sql.Integer) -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    affected <- sql """
      INSERT INTO typed_sql_port_savepoints VALUES (${value}::int4)
    """
    return affected

def failing_write() -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    _ <- sql """INSERT INTO typed_sql_port_savepoints VALUES (2)"""
    duplicate <- sql """INSERT INTO typed_sql_port_savepoints VALUES (1)"""
    return duplicate

def recover(result: Sql.Outcome(Sql.Integer)) -> Sql.Session<Unit>:
  match result:
    case Fail{_}: Sql.Session.pure(Unit, Unit{})
    case Done{_}: Sql.Session.fail(Unit, "Expected the inner insert to fail")

def recover_sql() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"1"})
    inner : Sql.Outcome(Sql.Integer) <- Sql.Session.attempt(Sql.Integer, failing_write())
    _ : Unit <- recover(inner)
    _ : Sql.Integer <- insert_value(Sql.Integer{"3"})
    return Unit{}

def values() -> Sql.Statement<List<&2, Sql.Integer>>:
  statement """
    SELECT value FROM typed_sql_port_savepoints ORDER BY value
  """

def verify_recovery(result: Sql.Outcome(List<&2, Sql.Integer>)) -> IO(Unit):
  match result:
    case Done{[Sql.Integer{"1"}, Sql.Integer{"3"}]}: IO.print("PASS savepoint rolls back a failed SQL statement and preserves the outer transaction")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "Unexpected committed rows after savepoint rollback")

def require_unit(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Fail{error}: IO.die(Unit, 1, error)
    case Done{value}:
      do IO<Unit>:
        return value

def check(action: Sql.Session<Unit>, verify_result: Sql.Outcome(Unit) -> IO(Unit), verify_rows: Sql.Outcome(List<&2, Sql.Integer>) -> IO(Unit), +pool: Sql.Pool) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    outcome : Sql.Outcome(Unit) <- Sql.transaction(Unit, pool, action)
    verify_result(outcome)
    rows : Sql.Outcome(List<&2, Sql.Integer>) <- Sql.run(List<&2, Sql.Integer>, pool, values())
    verify_rows(rows)
    return Done{Unit{}}

def run_probe(action: Sql.Session<Unit>, verify_result: Sql.Outcome(Unit) -> IO(Unit), verify_rows: Sql.Outcome(List<&2, Sql.Integer>) -> IO(Unit)) -> IO(Unit):
  do IO<Unit>:
    database : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    result : Sql.Outcome(Unit) <- Sql.with_pool(Unit, database, 1, check(action, verify_result, verify_rows))
    require_unit(result)

def recovery_probe() -> IO(Unit):
  run_probe(recover_sql(), require_unit, verify_recovery)

def write_then_fail() -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"3"})
    Sql.Session.fail(Sql.Integer, "inner rejected")

def middle() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"2"})
    inner : Sql.Outcome(Sql.Integer) <- Sql.Session.attempt(Sql.Integer, write_then_fail())
    _ : Unit <- recover(inner)
    _ : Sql.Integer <- insert_value(Sql.Integer{"4"})
    return Unit{}

def three_levels() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"1"})
    _ : Unit <- Sql.Session.transaction(Unit, middle())
    return Unit{}

def verify_deep(result: Sql.Outcome(List<&2, Sql.Integer>)) -> IO(Unit):
  match result:
    case Done{[Sql.Integer{"1"}, Sql.Integer{"2"}, Sql.Integer{"4"}]}: IO.print("PASS nested savepoints isolate failures at three levels")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "Unexpected committed rows at three levels")

def deep_probe() -> IO(Unit):
  run_probe(three_levels(), require_unit, verify_deep)

def propagate() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"1"})
    _ : Sql.Integer <- Sql.Session.transaction(Sql.Integer, insert_value(Sql.Integer{"2"}))
    _ : Sql.Integer <- Sql.Session.transaction(Sql.Integer, write_then_fail())
    return Unit{}

def require_failure(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Fail{"inner rejected"}:
      do IO<Unit>:
        return Unit{}
    case Fail{error}: IO.die(Unit, 1, error)
    case Done{_}: IO.die(Unit, 1, "Expected the nested failure to reach the outer transaction")

def verify_empty(result: Sql.Outcome(List<&2, Sql.Integer>)) -> IO(Unit):
  match result:
    case Done{[]}: IO.print("PASS outer rollback includes previously released savepoints")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "A write survived rollback of the outer transaction")

def propagation_probe() -> IO(Unit):
  run_probe(propagate(), require_failure, verify_empty)

def ignore_failed_sql(connection: Sql.Connection) -> IO(Sql.Outcome(Sql.Integer)):
  do IO<Sql.Outcome(Sql.Integer)>:
    _ : Sql.Outcome(Sql.Integer) <- Sql.Session.run(Sql.Integer, failing_write(), connection)
    return Done{Sql.Integer{"0"}}

def recover_swallowed() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"1"})
    inner : Sql.Outcome(Sql.Integer) <- Sql.Session.attempt(Sql.Integer, Sql.Session{ignore_failed_sql})
    _ : Unit <- recover(inner)
    _ : Sql.Integer <- insert_value(Sql.Integer{"3"})
    return Unit{}

def verify_swallowed(result: Sql.Outcome(List<&2, Sql.Integer>)) -> IO(Unit):
  match result:
    case Done{[Sql.Integer{"1"}, Sql.Integer{"3"}]}: IO.print("PASS a swallowed SQL error still rolls back its savepoint and returns failure")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "An aborted nested transaction committed")

def swallowed_probe() -> IO(Unit):
  run_probe(recover_swallowed(), require_unit, verify_swallowed)

def cancel_nested() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"2"})
    connection : Sql.Connection <- Sql.Session.connection()
    _ : Sql.Outcome(Unit) <- Sql.Session.lift(Sql.Outcome(Unit), Sql.cancel(connection))
    return Unit{}

def cancel_outer() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ : Sql.Integer <- insert_value(Sql.Integer{"1"})
    _ : Sql.Outcome(Unit) <- Sql.Session.attempt(Unit, cancel_nested())
    return Unit{}

def require_cancellation(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Fail{"PostgreSQL query cancelled"}:
      do IO<Unit>:
        return Unit{}
    case Fail{error}: IO.die(Unit, 1, error)
    case Done{_}: IO.die(Unit, 1, "Expected cancellation to end the outer transaction")

def verify_cancelled(result: Sql.Outcome(List<&2, Sql.Integer>)) -> IO(Unit):
  match result:
    case Done{[]}: IO.print("PASS cancellation inside a savepoint rolls back the outer transaction and the pool recovers")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "A write survived cancellation")

def nested_cancel_probe() -> IO(Unit):
  run_probe(cancel_outer(), require_cancellation, verify_cancelled)
