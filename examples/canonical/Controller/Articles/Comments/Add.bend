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

def add_valid(valid: Bool, database: String, user: Sql.Id<"users">, live: Bool, +slug: Api.ArticleSlug, body: String) -> IO(Api.CommentResponse):
  match valid:
    case False{}:
      do IO<Api.CommentResponse>:
        return Api.Comment422{"Write a comment of 1 to 20,000 characters"}
    case True{}:
      address = Api.encode_ArticleSlug(slug)
      do IO<Api.CommentResponse>:
        result <- sql(database) """
          INSERT INTO article_comments (article_id, author_id, body)
          SELECT id, ${user}, ${body} FROM articles WHERE slug = ${address}
        """
        return comment_response(result, live, slug)

def action(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug, input: Api.CommentForm) -> IO(Api.CommentResponse):
  Controller.SignedIn{database, raw_user, _} = context
  Api.CommentForm{body} = input
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +content = String.trim(body)
  add_valid(Nat.is_gt(String.length(content), 0n) && Nat.is_le(String.length(content), 20000n), database, user, live, slug, content)
