import Base
import bend-web-framework@0.1.1.0/Sql.bend as Sql

type Total is Data:
  Total{total: Sql.Integer}

def dependent() -> Sql.Session<Total>:
  do Sql.Session<Total>:
    value <- sql """
      SELECT 41::int4
    """
    incremented <- sql as Total """
      SELECT COALESCE(${value}::int4 + 1, 0)::int4 AS total
    """
    return incremented

def expect_value(result: Sql.Outcome(Total)) -> IO(Unit):
  match result:
    case Done{Total{Sql.Integer{"42"}}}: IO.print("PASS dependent typed statements in one transaction")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "Expected 42")

def finish(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Fail{error}: IO.die(Unit, 1, error)
    case Done{unit}:
      do IO<Unit>:
        return unit

def integer_value(result: Sql.Outcome(Sql.Integer)) -> IO(String):
  match result:
    case Done{Sql.Integer{value}}:
      do IO<String>:
        return value
    case Fail{error}: IO.die(String, 1, error)

def check(ok: Bool, +message: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ message)
    case False{}: IO.die(Unit, 1, message)

def backend() -> Sql.Statement<Sql.Integer>:
  statement """
    SELECT COALESCE(pg_backend_pid(), 0)::int4
  """

def row_count() -> Sql.Statement<Sql.Integer>:
  statement """
    SELECT COUNT(*) FROM typed_sql_port_rollback
  """

def fail_write() -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    _ <- sql """
      INSERT INTO typed_sql_port_rollback VALUES (1)
    """
    bad <- sql """
      INSERT INTO typed_sql_port_rollback VALUES (0)
    """
    return bad

def expect_failure(result: Sql.Outcome(Sql.Integer)) -> IO(Unit):
  match result:
    case Fail{_}:
      do IO<Unit>:
        return Unit{}
    case Done{_}: IO.die(Unit, 1, "Expected PostgreSQL failure")

def verify_rollback(+pool: Sql.Pool) -> IO(Unit):
  do IO<Unit>:
    before_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, backend())
    before : String <- integer_value(before_result)
    result : Sql.Outcome(Sql.Integer) <- Sql.transaction(Sql.Integer, pool, fail_write())
    expect_failure(result)
    after_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, backend())
    after : String <- integer_value(after_result)
    rows_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, row_count())
    rows : String <- integer_value(rows_result)
    check(String.eq(before, after) && String.eq(rows, "0"), "rollback reuses the same PostgreSQL backend")

def prepared_probe(value: Sql.Integer) -> Sql.Statement<Sql.Integer>:
  statement """
    SELECT COALESCE(${value}::int4, 0)::int4 AS pool_cache_probe
  """

def prepared_count(pattern: String) -> Sql.Statement<Sql.Integer>:
  statement """
    SELECT COUNT(*) FROM pg_prepared_statements WHERE statement LIKE ${pattern}
  """

def verify_preparation(+pool: Sql.Pool) -> IO(Unit):
  do IO<Unit>:
    first : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, prepared_probe(Sql.Integer{"7"}))
    a : String <- integer_value(first)
    second : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, prepared_probe(Sql.Integer{"8"}))
    b : String <- integer_value(second)
    count_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, prepared_count("%AS pool_cache_probe%"))
    count : String <- integer_value(count_result)
    check(String.eq(a, "7") && String.eq(b, "8") && String.eq(count, "1"), "server-prepared statement reused with new parameters")

type Label is Data:
  Label{label: String}

def pipeline_result(result: Sql.Outcome(Sql.Pair(Label, Sql.Integer))) -> IO(Unit):
  match result:
    case Done{(Label{"first"}, Sql.Integer{"2"})}: IO.print("PASS typed pipeline returns heterogeneous results in order")
    case Fail{error}: IO.die(Unit, 1, error)
    case _: IO.die(Unit, 1, "Unexpected SQL pipeline result")

def pipelined() -> Sql.Session<Sql.Pair(Label, Sql.Integer)>:
  label = statement as Label """
    SELECT 'first'::text AS label
  """
  count = statement """
    SELECT COUNT(*) FROM (VALUES (1), (2)) AS rows(id)
  """
  commands = Sql.pipeline_pair(Label, Sql.Integer, Sql.pipeline_statement(Label, label), Sql.pipeline_statement(Sql.Integer, count))
  Sql.pipeline(Sql.Pair(Label, Sql.Integer), commands)

def failed_pipeline() -> Sql.Session<Sql.Pair(Sql.Integer, Sql.Pair(Sql.Integer, Sql.Integer))>:
  write = statement """
    INSERT INTO typed_sql_port_rollback VALUES (1)
  """
  invalid = statement """
    INSERT INTO typed_sql_port_rollback VALUES (0)
  """
  count = statement """
    SELECT COUNT(*) FROM typed_sql_port_rollback
  """
  tail = Sql.pipeline_pair(Sql.Integer, Sql.Integer, Sql.pipeline_statement(Sql.Integer, invalid), Sql.pipeline_statement(Sql.Integer, count))
  commands = Sql.pipeline_pair(Sql.Integer, Sql.Pair(Sql.Integer, Sql.Integer), Sql.pipeline_statement(Sql.Integer, write), tail)
  Sql.pipeline(Sql.Pair(Sql.Integer, Sql.Pair(Sql.Integer, Sql.Integer)), commands)

def expect_pipeline_failure(result: Sql.Outcome(Sql.Pair(Sql.Integer, Sql.Pair(Sql.Integer, Sql.Integer)))) -> IO(Unit):
  match result:
    case Fail{_}:
      do IO<Unit>:
        return Unit{}
    case Done{_}: IO.die(Unit, 1, "Expected the middle pipeline statement to fail")

def verify_pipeline(+pool: Sql.Pool) -> IO(Unit):
  do IO<Unit>:
    typed : Sql.Outcome(Sql.Pair(Label, Sql.Integer)) <- Sql.transaction(Sql.Pair(Label, Sql.Integer), pool, pipelined())
    pipeline_result(typed)
    before_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, backend())
    before : String <- integer_value(before_result)
    failed : Sql.Outcome(Sql.Pair(Sql.Integer, Sql.Pair(Sql.Integer, Sql.Integer))) <- Sql.transaction(Sql.Pair(Sql.Integer, Sql.Pair(Sql.Integer, Sql.Integer)), pool, failed_pipeline())
    expect_pipeline_failure(failed)
    after_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, backend())
    after : String <- integer_value(after_result)
    rows_result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, row_count())
    rows : String <- integer_value(rows_result)
    check(String.eq(before, after) && String.eq(rows, "0"), "failed pipeline drains, rolls back and reuses the same backend")

def cancel_soon(connection: Sql.Connection) -> IO(Unit):
  do IO<Unit>:
    IO.sleep(500)
    requested : Sql.Outcome(Unit) <- Sql.cancel(connection)
    finish(requested)

def slow_transaction() -> Sql.Session<Unit>:
  do Sql.Session<Unit>:
    _ <- sql """
      INSERT INTO typed_sql_port_rollback VALUES (1)
    """
    connection : Sql.Connection <- Sql.Session.connection()
    _ : Unit <- Sql.Session.lift(Unit, IO.spawn(Unit, cancel_soon(connection)))
    _ <- sql """
      SELECT 1::int4 FROM pg_sleep(8)
    """
    return Unit{}

def verify_cancelled(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Fail{"PostgreSQL query cancelled"}:
      do IO<Unit>:
        return Unit{}
    case Fail{error}: IO.die(Unit, 1, error)
    case Done{_}: IO.die(Unit, 1, "Long PostgreSQL query should have been cancelled")

def verify_cancellation(+pool: Sql.Pool) -> IO(Unit):
  do IO<Unit>:
    cancelled : Sql.Outcome(Unit) <- Sql.transaction(Unit, pool, slow_transaction())
    verify_cancelled(cancelled)
    result : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, row_count())
    rows : String <- integer_value(result)
    check(String.eq(rows, "0"), "active cancellation rolls back writes and leaves the pool usable")

def held_connection() -> Sql.Session<Sql.Integer>:
  do Sql.Session<Sql.Integer>:
    _ : Unit <- Sql.Session.lift(Unit, IO.sleep(300))
    pid <- sql """
      SELECT COALESCE(pg_backend_pid(), 0)::int4
    """
    return pid

def verify_capacity(+pool: Sql.Pool) -> IO(Unit):
  do IO<Unit>:
    pending : Chan(Sql.Outcome(Sql.Integer)) <- IO.fork(Sql.Outcome(Sql.Integer), Sql.transaction(Sql.Integer, pool, held_connection()))
    IO.sleep(50)
    second : Sql.Outcome(Sql.Integer) <- Sql.run(Sql.Integer, pool, backend())
    first : Sql.Outcome(Sql.Integer) <- IO.join(Sql.Outcome(Sql.Integer), pending)
    a : String <- integer_value(first)
    b : String <- integer_value(second)
    check(String.eq(a, b), "concurrent callers wait for the only pooled connection")

def check_transactions(+pool: Sql.Pool) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    value : Sql.Outcome(Total) <- Sql.transaction(Total, pool, dependent())
    expect_value(value)
    verify_rollback(pool)
    return Done{Unit{}}

def check_preparation(pool: Sql.Pool) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    verify_preparation(pool)
    return Done{Unit{}}

def check_pipeline(pool: Sql.Pool) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    verify_pipeline(pool)
    return Done{Unit{}}

def check_cancellation(pool: Sql.Pool) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    verify_cancellation(pool)
    return Done{Unit{}}

def check_capacity(pool: Sql.Pool) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    verify_capacity(pool)
    return Done{Unit{}}

def pool_probe(check: @+pool: Sql.Pool -> IO(Sql.Outcome(Unit))) -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    result : Sql.Outcome(Unit) <- Sql.with_pool(Unit, db, 1, check)
    finish(result)

def transaction_probe() -> IO(Unit):
  pool_probe(check_transactions)

def preparation_probe() -> IO(Unit):
  pool_probe(+pool => check_preparation(pool))

def pipeline_probe() -> IO(Unit):
  pool_probe(+pool => check_pipeline(pool))

def cancellation_probe() -> IO(Unit):
  pool_probe(+pool => check_cancellation(pool))

def capacity_probe() -> IO(Unit):
  pool_probe(+pool => check_capacity(pool))
