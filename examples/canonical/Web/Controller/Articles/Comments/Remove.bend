import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../Responses.bend as Responses

def action(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug, input: Api.DeleteComment) -> IO(Api.CommentResponse):
  Controller.SignedIn{database, user, _} = context
  Api.DeleteComment{comment} = input
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.CommentResponse>:
    result <- sql(database) """
      DELETE FROM article_comments
      WHERE id::text = ${comment} AND author_id = ${user}
        AND article_id = (SELECT id FROM articles WHERE slug = ${target})
    """
    return Responses.comment(result, live, address)
