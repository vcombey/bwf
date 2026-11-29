import Base
import ../libs/postgres_runtime/Postgres.bend as Pg
import ../libs/sql/Sql.bend as Sql
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/Session.bend as Session
import ../examples/canonical/Application/Journal.openapi.yaml as Api

def joined(config: Controller.Config) -> IO(Result<&2, &2, String, List<&2, Sql.Pair(String, Maybe<&2, String>)>>):
  do IO<Result<&2, &2, String, List<&2, Sql.Pair(String, Maybe<&2, String>)>>>:
    rows <- sql """
      SELECT u.email, a.title
      FROM users AS u
      LEFT JOIN articles AS a ON u.id = a.author_id
    """
    return rows

def count(db: String) -> IO(Result<&2, &2, String, Sql.Integer>):
  do IO<Result<&2, &2, String, Sql.Integer>>:
    total <- sql(db) """
      SELECT COUNT(*) FROM users
    """
    return total

def quoted(db: String, value: Sql.Integer) -> IO(Result<&2, &2, String, Sql.Pair(String, Maybe<&2, Sql.Integer>)>):
  do IO<Result<&2, &2, String, Sql.Pair(String, Maybe<&2, Sql.Integer>)>>:
    rows <- sql(db) """
      WITH literal AS (
        SELECT $quoted$${literal}"""$quoted$ AS label, ${value}::bigint AS value
      )
      SELECT literal.* FROM literal
      /* ${also_a_comment} /* nested */ */
    """
    return rows

def verify_quoted_values(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS TypedSQL binds an int8, preserves SQL quotes and ignores comments")
    case False{}: IO.die(Unit, 1, "Unexpected TypedSQL values")

def verify_quotes(result: Result<&2, &2, String, Sql.Pair(String, Maybe<&2, Sql.Integer>)>) -> IO(Unit):
  match result:
    case Done{(label, Some{Sql.Integer{number}})}:
      verify_quoted_values(String.eq(label, "${literal}\"\"\"") && String.eq(number, "42"))
    case _: IO.die(Unit, 1, "Unexpected TypedSQL values")

def named_settings(db: String) -> IO(Sql.Outcome(Api.AccountSettings)):
  do IO<Sql.Outcome(Api.AccountSettings)>:
    settings <- sql(db) as Api.AccountSettings """
      SELECT 'image'::text AS image, 'email'::text AS email,
             'bio'::text AS bio, 'username'::text AS username
    """
    return settings

def verify_named_settings(result: Sql.Outcome(Api.AccountSettings)) -> IO(Unit):
  match result:
    case Done{Api.AccountSettings{"username", "email", "bio", "image"}}:
      IO.print("PASS TypedSQL constructs an OpenAPI record by column label")
    case _: IO.die(Unit, 1, "TypedSQL assigned a column to the wrong field")

def verify_rollback_error(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS TypedSQL validates RETURNING before commit")
    case False{}: IO.die(Unit, 1, "Unexpected SQL contract error")

def verify_rollback(write: Result<&2, &2, String, Sql.Rows>, read: Result<&2, &2, String, Maybe<&2, String>>) -> IO(Unit):
  match write read:
    case Fail{error} Done{None{}}:
      verify_rollback_error(String.eq(error, "SQL result column name or type changed"))
    case Done{_} _: IO.die(Unit, 1, "TypedSQL accepted a mismatched RETURNING column")
    case Fail{_} Done{Some{_}}: IO.die(Unit, 1, "TypedSQL write did not roll back")
    case Fail{_} Fail{error}: IO.die(Unit, 1, "Cannot verify TypedSQL rollback: " ++ error)

def main() -> IO(Unit):
  do IO<Unit>:
    +db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    quotes : Result<&2, &2, String, Sql.Pair(String, Maybe<&2, Sql.Integer>)> <- quoted(db, Sql.Integer{"42"})
    verify_quotes(quotes)
    settings : Sql.Outcome(Api.AccountSettings) <- named_settings(db)
    verify_named_settings(settings)
    +id : String <- Session.random_token(8n)
    write : Result<&2, &2, String, Sql.Rows> <- Sql.checked_query(db,
      "insert into users (id, email, password_hash) values ($1, $1, 'unused') returning id",
      [Some{id}], [25], [Pg.Column{"id", 16, False{}}], Pg.Optional{})
    read <- sql(db) """
      SELECT id FROM users WHERE id = ${id}
    """
    verify_rollback(write, read)
