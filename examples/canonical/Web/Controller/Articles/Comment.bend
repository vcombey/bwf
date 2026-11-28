import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller

def completed(result: Sql.Outcome(Sql.Integer), slug: Api.ArticleSlug) -> Api.CommentResponse:
  match result:
    case Fail{_}: Api.Comment500{"Request failed"}
    case Done{Sql.Integer{"0"}}: Api.Comment404{"Article or comment not found"}
    case Done{_}: Api.Comment303{Contract.To{Api.target_article(slug)}}

def add_valid(valid: Bool, database: String, user: String, +slug: Api.ArticleSlug, body: String) -> IO(Api.CommentResponse):
  match valid:
    case False{}: IO.pure(Api.CommentResponse, Api.Comment422{"Write a comment of 1 to 20,000 characters"})
    case True{}:
      address = Api.encode_ArticleSlug(slug)
      do IO<Api.CommentResponse>:
        result <- sql(database) """
          INSERT INTO article_comments (article_id, author_id, body)
          SELECT id, ${user}, ${body} FROM articles WHERE slug = ${address}
        """
        return completed(result, slug)

def add(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.CommentForm) -> IO(Api.CommentResponse):
  Controller.SignedIn{database, user, _} = context
  Api.CommentForm{body} = input
  +content = String.trim(body)
  add_valid(Nat.is_gt(String.length(content), 0n) && Nat.is_le(String.length(content), 20000n), database, user, slug, content)

def remove(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.DeleteComment) -> IO(Api.CommentResponse):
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
    return completed(result, address)
