import Base
import bend-web-framework@0.1.1.0/Sql.bend as Sql
import bend-web-framework@0.1.1.0/Postgres.bend as Pg

def verify_values(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS PostgreSQL bound parameters, NULL and Unicode")
    case False{}: IO.die(Unit, 1, "Wrong values")

def verify(result: Result<&2, &2, String, Sql.Rows>) -> IO(Unit):
  match result:
    case Done{[ [Some{value}, None{}, Some{number}] ]}:
      verify_values(String.eq(value, "é'; DROP TABLE users;--") && String.eq(number, "42"))
    case Done{_}: IO.die(Unit, 1, "Unexpected PostgreSQL result")
    case Fail{error}: IO.die(Unit, 1, error)

def main() -> IO(Unit):
  do IO<Unit>:
    database : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    rows : Result<&2, &2, String, Sql.Rows> <- Sql.query(database, "select $1::text, $2::text, 42", [Some{"é'; DROP TABLE users;--"}, None{}])
    verify(rows)
