import Base
import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/ErrorPage.bend as ErrorPage
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import ../examples/canonical/openapi.yaml as Api

def task_value(db: String, number: String) -> Action.Task<ErrorPage.Error, Maybe<&2, String>>:
  do Action.Task<ErrorPage.Error, Maybe<&2, String>>:
    result <- sql(db) """SELECT 'unused'::text WHERE ${number}::text::int = 1 LIMIT 1"""
    return result

def verify_task(empty: Result<&1, &1, ErrorPage.Error, Maybe<&2, String>>,
                failed: Result<&1, &1, ErrorPage.Error, Maybe<&2, String>>) -> IO(Unit):
  match empty failed:
    case Done{None{}} Fail{ErrorPage.Internal{}}: IO.print("PASS TypedSQL keeps a successful empty query distinct from a task failure")
    case _ _: IO.die(Unit, 1, "Unexpected SQL task result")

def favorite_result(selected: String) -> Api.FavoriteResponse:
  match selected:
    case "ok": Api.Favorite204{}
    case _: Api.Favorite500{}

def favorite(keep: Bool) -> IO(Api.FavoriteResponse):
  -R = Api.FavoriteResponse
  Action.run(R, do Action.Task<R, R>:
    value <- sql """SELECT NULL::text"""
    selected <- sql """SELECT COALESCE(${value}::text, 'ok') WHERE ${keep} LIMIT 1"""
    return favorite_result(selected))

def verify_favorite(found: Api.FavoriteResponse, missing: Api.FavoriteResponse) -> IO(Unit):
  match found missing:
    case Api.Favorite204{} Api.Favorite404{}:
      IO.print("PASS TypedSQL requires optional rows in an action and preserves nullable columns")
    case _ _: IO.die(Unit, 1, "Unexpected SQL action result")

def publication(+slug: String) -> IO(Api.ArticlePublicationResponse):
  -R = Api.ArticlePublicationResponse
  Action.run(R, do Action.Task<R, R>:
    article <- sql as Api.PublishedArticle """
      SELECT COALESCE(${slug}::text, '') AS slug WHERE ${slug} <> 'missing' LIMIT 1
    """
    return Api.ArticlePublication201{article})

def verify_publication(found: Api.ArticlePublicationResponse, missing: Api.ArticlePublicationResponse, invalid: Api.ArticlePublicationResponse) -> IO(Unit):
  match found missing invalid:
    case Api.ArticlePublication201{_} Api.ArticlePublication500{} Api.ArticlePublication500{}:
      IO.print("PASS TypedSQL returns 500 for a missing required row without a 404 or an invalid projected slug")
    case _ _ _: IO.die(Unit, 1, "Unexpected publication result")

def article(format: Accept.Representation, number: String) -> IO(Api.ArticlePageResponse<format>):
  Action.run(Api.ArticlePageResponse<format>, do Action.Task<
    Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
    rows <- sql """SELECT username FROM users ORDER BY username"""
    profile <- sql as Api.AccountSettings """
      SELECT 'image'::text AS image, 'email'::text AS email,
             'bio'::text AS bio, 'username'::text AS username
      WHERE ${number}::text::int = 1 LIMIT 1
    """
    return Api.ArticlePageUnchanged{})

def verify_article(missing: Api.ArticlePageResponse<Accept.Html{}>, failed: Api.ArticlePageResponse<Accept.Json{}>) -> IO(Unit):
  match missing failed:
    case Api.ArticlePage404{} Api.ArticlePage500{}:
      IO.print("PASS indexed SQL actions distinguish missing records from database failures")
    case _ _: IO.die(Unit, 1, "Unexpected indexed SQL response")

def action_queries() -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    found : Api.FavoriteResponse <- favorite(True{})
    missing : Api.FavoriteResponse <- favorite(False{})
    verify_favorite(found, missing)
    published : Api.ArticlePublicationResponse <- publication("ok")
    absent_row : Api.ArticlePublicationResponse <- publication("missing")
    invalid : Api.ArticlePublicationResponse <- publication("..")
    verify_publication(published, absent_row, invalid)
    absent : Api.ArticlePageResponse<Accept.Html{}> <- article(Accept.Html{}, "0")
    failure : Api.ArticlePageResponse<Accept.Json{}> <- article(Accept.Json{}, "invalid")
    verify_article(absent, failure)
    return Done{Unit{}}

def verify_actions(actions: Sql.Outcome(Unit)) -> IO(Unit):
  match actions:
    case Done{_}: do IO<Unit>: return Unit{}
    case Fail{detail}: IO.die(Unit, 1, detail)

def main() -> IO(Unit):
  do IO<Unit>:
    +db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    empty : Result<&1, &1, ErrorPage.Error, Maybe<&2, String>> <- Action.execute(ErrorPage.Error, Maybe<&2, String>, task_value(db, "0"))
    failed : Result<&1, &1, ErrorPage.Error, Maybe<&2, String>> <- Action.execute(ErrorPage.Error, Maybe<&2, String>, task_value(db, "invalid"))
    verify_task(empty, failed)
    actions : Sql.Outcome(Unit) <- Sql.with_application_pool(Unit, db, 1, _ => action_queries())
    verify_actions(actions)
