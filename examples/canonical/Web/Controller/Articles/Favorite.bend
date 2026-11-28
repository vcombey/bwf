import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller

def completed(result: Sql.Outcome(Sql.Integer), slug: Api.ArticleSlug) -> Api.SocialResponse:
  match result:
    case Fail{_}: Api.Social500{"Request failed"}
    case Done{_}: Api.Social303{Contract.To{Api.target_article(slug)}}

def add(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.SocialResponse):
  Controller.SignedIn{database, user, _} = context
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.SocialResponse>:
    result <- sql(database) """
      INSERT INTO article_favorites (user_id, article_id) SELECT ${user}, id FROM articles WHERE slug = ${target}
      ON CONFLICT DO NOTHING
    """
    return completed(result, address)

def remove(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.SocialResponse):
  Controller.SignedIn{database, user, _} = context
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.SocialResponse>:
    result <- sql(database) """
      DELETE FROM article_favorites WHERE user_id = ${user} AND article_id = (SELECT id FROM articles WHERE slug = ${target})
    """
    return completed(result, address)
