import Base
import bend-web-framework@0.1.0.0/Sql.bend as Sql

def array_roundtrip(db: String, values: List<&2, Maybe<&2, String>>) -> IO(Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, String>>>>):
  do IO<Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, String>>>>>:
    result <- sql(db) """
      SELECT ${values}::text[]
    """
    return result

def check_values(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS array values and NULL roundtrip")
    case False{}: IO.die(Unit, 1, "Unexpected array values")

def array_result(reply: Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, String>>>>) -> IO(Unit):
  match reply:
    case Done{Some{[Some{a}, None{}, Some{b}, Some{c}]}}:
      check_values(String.eq(a, "NULL") && String.eq(b, "comma, quote\" and slash\\") && String.is_empty(c))
    case Fail{message}: IO.die(Unit, 1, message)
    case _: IO.die(Unit, 1, "Unexpected array roundtrip")

def enum_roundtrip(db: String, moods: List<&2, Maybe<&2, Sql.Enum<"public.typed_sql_test_mood">>>) -> IO(Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, Sql.Enum<"public.typed_sql_test_mood">>>>>):
  do IO<Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, Sql.Enum<"public.typed_sql_test_mood">>>>>>:
    result <- sql(db) """
      SELECT ${moods}::typed_sql_test_mood[]
    """
    return result

def enum_result(reply: Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, Sql.Enum<"public.typed_sql_test_mood">>>>>) -> IO(Unit):
  match reply:
    case Done{Some{[Some{Sql.Enum{"happy"}}, None{}]}}: IO.print("PASS named enum array across databases")
    case Fail{message}: IO.die(Unit, 1, message)
    case _: IO.die(Unit, 1, "Unexpected enum array")

def command_result(reply: Result<&2, &2, String, Sql.Integer>) -> IO(Unit):
  match reply:
    case Done{Sql.Integer{"1"}}: IO.print("PASS affected rows")
    case Fail{message}: IO.die(Unit, 1, message)
    case _: IO.die(Unit, 1, "Unexpected affected row count")

def array_probe() -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    arrays : Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, String>>>> <- array_roundtrip(db, [Some{"NULL"}, None{}, Some{"comma, quote\" and slash\\"}, Some{""}])
    array_result(arrays)

def enum_probe() -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    enums : Result<&2, &2, String, Maybe<&2, List<&2, Maybe<&2, Sql.Enum<"public.typed_sql_test_mood">>>>> <- enum_roundtrip(db, [Some{Sql.Enum{"happy"}}, None{}])
    enum_result(enums)

def affected_probe() -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    command <- sql(db) """
      UPDATE typed_sql_test_items SET name = name WHERE name = 'First'
    """
    command_result(command)
