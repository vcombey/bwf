import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def comment_response(result: Sql.Outcome(Sql.Integer), live: Bool, slug: Api.ArticleSlug) -> Api.CommentResponse:
  match result live:
    case Fail{_} _: Api.Comment500{"Request failed"}
    case Done{Sql.Integer{"0"}} _: Api.Comment404{"Article or comment not found"}
    case Done{_} True{}: Api.Comment204{}
    case Done{_} False{}: Api.Comment303{Contract.To{Api.target_article(slug)}}

def action(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug, input: Api.DeleteComment) -> IO(Api.CommentResponse):
  Controller.SignedIn{database, raw_user, _} = context
  Api.DeleteComment{comment} = input
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.CommentResponse>:
    result <- sql(database) """
      DELETE FROM article_comments
      WHERE id::text = ${comment} AND author_id = ${user}
        AND article_id = (SELECT id FROM articles WHERE slug = ${target})
    """
    return comment_response(result, live, address)
