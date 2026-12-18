import Base
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Postgres.bend as Pg

def verified_count(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS 80000 PostgreSQL rows")
    case False{}: IO.die(Unit, 1, "Unexpected count from the large SELECT")

def verify_large(result: Result<&2, &2, String, List<&2, Sql.Pair(Maybe<&2, Sql.Integer>, Maybe<&2, String>)>>) -> IO(Unit):
  match result:
    case Done{(Some{Sql.Integer{"1"}}, None{}) <> rest}:
      verified_count(Nat.is_eq(List.length(&2, Sql.Pair(Maybe<&2, Sql.Integer>, Maybe<&2, String>), rest), 79999n))
    case Fail{message}: IO.die(Unit, 1, message)
    case _: IO.die(Unit, 1, "Unexpected values from the large SELECT")

def verify_rollback(write: Result<&1, &1, U32 & String, List<&2, Sql.Rows>>, after: Result<&2, &2, String, Sql.Integer>) -> IO(Unit):
  match write after:
    case Fail{_} Done{Sql.Integer{"0"}}: IO.print("PASS PostgreSQL batch rollback and subsequent query")
    case _ _: IO.die(Unit, 1, "The first write survived a failed batch")

def verify_bytes_length(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS 1 MiB bytea")
    case False{}: IO.die(Unit, 1, "Truncated bytea field")

def verify_bytes(reply: Result<&2, &2, String, Maybe<&2, Sql.Bytes>>) -> IO(Unit):
  match reply:
    case Done{Some{Sql.Bytes{hex, _}}}:
      verify_bytes_length(Nat.is_eq(String.length(hex), U32.to_nat(2097152)))
    case Fail{message}: IO.die(Unit, 1, message)
    case _: IO.die(Unit, 1, "Expected a bytea field")

def main() -> IO(Unit):
  do IO<Unit>:
    +db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    large <- sql(db) """
      SELECT i::int4, NULL::text FROM generate_series(1, ${Sql.Integer{"80000"}}::int4) AS i
    """
    verify_large(large)
    failed : Result<&1, &1, U32 & String, List<&2, Sql.Rows>> <- Pg.transaction(db,
      [
        Pg.Statement{"insert into typed_sql_port_rollback values ($1)", [Some{"1"}]},
        Pg.Statement{"insert into typed_sql_port_rollback values ($1)", [Some{"0"}]}
      ])
    remaining <- sql(db) """
      SELECT COUNT(*) FROM typed_sql_port_rollback
    """
    verify_rollback(failed, remaining)
    bytes <- sql(db) """
      SELECT decode(repeat('ab', 1048576), 'hex')
    """
    verify_bytes(bytes)
