import Base
import ../../../Application/Journal.bend as Journal
import ../../View/Feed.bsx as Feed
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller

def control(row: Sql.Outcome(Maybe<&2, Journal.Entry>), slug: Api.ArticleSlug) -> Api.FavoriteResponse:
  match row:
    case Fail{_}: Api.Favorite500{"Request failed"}
    case Done{None{}}: Api.Favorite404{"Article not found"}
    case Done{Some{Journal.Entry{_, _, _, _, _, _, _, Sql.Integer{likes}, mine, _, _}}}:
      Api.Favorite200Fragment{Feed.favorite_control(slug, likes, mine, True{})}

def completed(result: Sql.Outcome(Sql.Integer), fragment: Bool, database: String, user: String, +slug: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  match result fragment:
    case Fail{_} _: IO.pure(Api.FavoriteResponse, Api.Favorite500{"Request failed"})
    case Done{_} False{}: IO.pure(Api.FavoriteResponse, Api.Favorite303{Contract.To{Api.target_article(slug)}})
    case Done{_} True{}:
      do IO<Api.FavoriteResponse>:
        row : Sql.Outcome(Maybe<&2, Journal.Entry>) <- Journal.article(database, user, Api.encode_ArticleSlug(slug))
        return control(row, slug)

def add(context: Controller.SignedIn, fragment: Bool, slug: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  Controller.SignedIn{+database, +user, _} = context
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.FavoriteResponse>:
    result <- sql(database) """
      INSERT INTO article_favorites (user_id, article_id) SELECT ${user}, id FROM articles WHERE slug = ${target}
      ON CONFLICT DO NOTHING
    """
    completed(result, fragment, database, user, address)

def remove(context: Controller.SignedIn, fragment: Bool, slug: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  Controller.SignedIn{+database, +user, _} = context
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.FavoriteResponse>:
    result <- sql(database) """
      DELETE FROM article_favorites WHERE user_id = ${user} AND article_id = (SELECT id FROM articles WHERE slug = ${target})
    """
    completed(result, fragment, database, user, address)
