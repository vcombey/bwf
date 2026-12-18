import Base
import bend-web-framework@0.1.2.0/Postgres.bend as Pg
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Session.bend as Session
import ./fixtures/typedsql.openapi.yaml as Api

def joined() -> IO(Result<&2, &2, String, List<&2, Sql.BwfRowPair(String, Maybe<&2, String>)>>):
  do IO<Result<&2, &2, String, List<&2, Sql.BwfRowPair(String, Maybe<&2, String>)>>>:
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

def quoted(db: String, value: Sql.Integer) -> IO(Result<&2, &2, String, Sql.BwfRowPair(String, Maybe<&2, Sql.Integer>)>):
  do IO<Result<&2, &2, String, Sql.BwfRowPair(String, Maybe<&2, Sql.Integer>)>>:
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

def verify_quotes(result: Result<&2, &2, String, Sql.BwfRowPair(String, Maybe<&2, Sql.Integer>)>) -> IO(Unit):
  match result:
    case Done{(label, Some{Sql.Integer{number}})}:
      verify_quoted_values(String.eq(label, "${literal}\"\"\"") && String.eq(number, "42"))
    case _: IO.die(Unit, 1, "Unexpected TypedSQL values")

def named_settings(db: String) -> IO(Sql.Outcome(Api.AccountSettings)):
  sql(db) as Api.AccountSettings """
    SELECT 'image'::text AS image, 'email'::text AS email,
           'bio'::text AS bio, 'username'::text AS username
  """

def verify_named_settings(result: Sql.Outcome(Api.AccountSettings)) -> IO(Unit):
  match result:
    case Done{Api.AccountSettings{"username", "email", "bio", "image"}}:
      IO.print("PASS TypedSQL constructs an OpenAPI record by column label")
    case _: IO.die(Unit, 1, "TypedSQL assigned a column to the wrong field")

type ProjectedAuthor is Data:
  ProjectedAuthor{name: String, bio: Maybe<&2, String>, tags: List<&2, String>}

type ProjectedArticle is Data:
  ProjectedArticle{title: String, author: ProjectedAuthor}

def projected_article(db: String, tags: List<&2, Maybe<&2, String>>) -> IO(Sql.Outcome(ProjectedArticle)):
  do IO<Sql.Outcome(ProjectedArticle)>:
    article <- sql(db) as ProjectedArticle """
      SELECT NULL::text AS "author.bio", 'Bend'::text AS title,
        COALESCE(${tags}::text[], '{}'::text[]) AS "author.tags", 'Alice'::text AS "author.name"
    """
    return article

def verify_array_error(valid: Bool) -> IO(Unit):
  match valid:
    case True{}: IO.print("PASS TypedSQL projects nested records, reorders columns and rejects unexpected NULL elements")
    case False{}: IO.die(Unit, 1, "Unexpected array decoder failure")

def verify_projection(good: Sql.Outcome(ProjectedArticle), bad: Sql.Outcome(ProjectedArticle)) -> IO(Unit):
  match good bad:
    case Done{ProjectedArticle{"Bend", ProjectedAuthor{"Alice", None{}, ["sql"]}}} Fail{detail}:
      verify_array_error(String.eq(detail, "Unexpected SQL NULL array element"))
    case _ _: IO.die(Unit, 1, "Unexpected nested TypedSQL projection")

def verify_rollback_error(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS TypedSQL validates RETURNING before commit")
    case False{}: IO.die(Unit, 1, "Unexpected SQL contract error")

def verify_rollback(write: Result<&2, &2, String, Sql.Rows>, read: Sql.Outcome(Maybe<&2, Sql.Id<"users">>)) -> IO(Unit):
  match write read:
    case Fail{error} Done{None{}}:
      verify_rollback_error(String.eq(error, "SQL result column name or type changed"))
    case Done{_} _: IO.die(Unit, 1, "TypedSQL accepted a mismatched RETURNING column")
    case Fail{_} Done{Some{_}}: IO.die(Unit, 1, "TypedSQL write did not roll back")
    case Fail{_} Fail{error}: IO.die(Unit, 1, "Cannot verify TypedSQL rollback: " ++ error)

def verify_order(before: Sql.Outcome(Bool), inserted: Sql.Outcome(Sql.Integer), removed: Sql.Outcome(Sql.Integer)) -> IO(Unit):
  match before inserted removed:
    case Done{False{}} Done{Sql.Integer{"1"}} Done{Sql.Integer{"1"}}:
      IO.print("PASS TypedSQL expressions defer the write until the IO step")
    case _ _ _: IO.die(Unit, 1, "Unexpected SQL expression execution order")

def deferred_write(+db: String, +email: String) -> IO(Unit):
  insert = sql(db) """
    INSERT INTO users (email, password_hash) VALUES (${email}, 'unused')
  """
  do IO<Unit>:
    before <- sql(db) """SELECT EXISTS (SELECT FROM users WHERE email = ${email})"""
    inserted : Sql.Outcome(Sql.Integer) <- insert
    removed <- sql(db) """DELETE FROM users WHERE email = ${email} AND password_hash = 'unused'"""
    verify_order(before, inserted, removed)

def verify_parameters(result: Sql.Outcome(Bool)) -> IO(Unit):
  match result:
    case Done{True{}}: IO.print("PASS TypedSQL binds refined OpenAPI values")
    case _: IO.die(Unit, 1, "Unexpected refined SQL parameters")

def refined(db: String, +username: Api.Username, page: Api.PageNumber, count: Api.ArticleFavoritesCount) -> IO(Unit):
  optional : Maybe<&2, Api.Username> = Some{username}
  missing : Maybe<&2, Api.Username> = None{}
  do IO<Unit>:
    result <- sql(db) """
      SELECT COALESCE(
        ${username}::text = 'O''Neil + %' AND ${optional}::text = ${username}
        AND ${missing}::text IS NULL AND ${page}::int = 17 AND ${count}::bigint = 42, false)
    """
    verify_parameters(result)

def parameters(db: String, name: Sql.Outcome(Api.Username), page: Sql.Outcome(Api.PageNumber), count: Sql.Outcome(Api.ArticleFavoritesCount)) -> IO(Unit):
  match name page count:
    case Done{n} Done{p} Done{c}: refined(db, n, p, c)
    case _ _ _: IO.die(Unit, 1, "Invalid refined SQL fixture")

def verify_bounds(result: Sql.Outcome(Bool)) -> IO(Unit):
  match result:
    case Done{True{}}: IO.print("PASS TypedSQL binds U32 and optional U32 as bigint without truncation")
    case _: IO.die(Unit, 1, "Unexpected U32 SQL parameters")

def unix_bounds(db: String, zero: U32, filters: Api.ArticleSearch) -> IO(Unit):
  Api.ArticleSearch{_, _, from_unix, until_unix} = filters
  do IO<Unit>:
    result <- sql(db) """
      SELECT COALESCE(${zero}::bigint = 0 AND ${from_unix}::bigint = 4294967295
        AND ${until_unix}::bigint IS NULL, false)
    """
    verify_bounds(result)

def main() -> IO(Unit):
  do IO<Unit>:
    +db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    quotes : Result<&2, &2, String, Sql.BwfRowPair(String, Maybe<&2, Sql.Integer>)> <- quoted(db, Sql.Integer{"42"})
    verify_quotes(quotes)
    unix_bounds(db, 0, Api.ArticleSearch{None{}, None{}, Some{4294967295}, None{}})
    parameters(db, Api.make_Username("O'Neil + %"), Api.make_PageNumber(17), Api.make_ArticleFavoritesCount("42"))
    settings : Sql.Outcome(Api.AccountSettings) <- named_settings(db)
    verify_named_settings(settings)
    good : Sql.Outcome(ProjectedArticle) <- projected_article(db, [Some{"sql"}])
    bad : Sql.Outcome(ProjectedArticle) <- projected_article(db, [None{}])
    verify_projection(good, bad)
    +id : String <- Session.random_token(8n)
    deferred_write(db, "deferred-" ++ id ++ "@example.test")
    write : Result<&2, &2, String, Sql.Rows> <- Sql.checked_query(db,
      "insert into users (email, password_hash) values ($1, 'unused') returning id",
      [Some{id}], [25], [Pg.Column{"id", 16, False{}}], Pg.Optional{})
    read <- sql(db) """
      SELECT id FROM users WHERE email = ${id}
    """
    verify_rollback(write, read)
