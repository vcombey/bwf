import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../Responses.bend as Responses

def add_valid(valid: Bool, database: String, user: String, live: Bool, +slug: Api.ArticleSlug, body: String) -> IO(Api.CommentResponse):
  match valid:
    case False{}: IO.pure(Api.CommentResponse, Api.Comment422{"Write a comment of 1 to 20,000 characters"})
    case True{}:
      address = Api.encode_ArticleSlug(slug)
      do IO<Api.CommentResponse>:
        result <- sql(database) """
          INSERT INTO article_comments (article_id, author_id, body)
          SELECT id, ${user}, ${body} FROM articles WHERE slug = ${address}
        """
        return Responses.comment(result, live, slug)

def action(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug, input: Api.CommentForm) -> IO(Api.CommentResponse):
  Controller.SignedIn{database, user, _} = context
  Api.CommentForm{body} = input
  +content = String.trim(body)
  add_valid(Nat.is_gt(String.length(content), 0n) && Nat.is_le(String.length(content), 20000n), database, user, live, slug, content)
