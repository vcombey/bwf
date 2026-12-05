import Base
import ../../openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Text as Text
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql
import ../../Model/Article/Draft.bend as Draft

def created(format: Accept.Representation, result: Sql.Outcome(Api.ArticleSlug)) -> Api.ArticlePublicationResponse<format>:
  match format result:
    case Accept.Json{} Done{slug}: Api.ArticlePublication201{Api.PublishedArticle{Api.encode_ArticleSlug(slug)}}
    case Accept.Html{} Done{slug}: Api.ArticlePublication303{Contract.To{Api.target_article(slug)}}
    case _ Fail{_}: Api.ArticlePublication500{"Request failed"}

def article_saved(format: Accept.Representation, result: Sql.Outcome(Maybe<&2, String>)) -> Api.ArticlePublicationResponse<format>:
  match result:
    case Done{Some{slug}}: created(format, Api.make_ArticleSlug(slug))
    case _: Api.ArticlePublication500{"Article insert did not return a slug"}

def publish(prepared: Maybe<&2, Api.ArticleForm>, context: Controller.SignedIn, format: Accept.Representation) -> IO(Api.ArticlePublicationResponse<format>):
  match prepared:
    case None{}:
      do IO<Api.ArticlePublicationResponse<format>>:
        return Api.ArticlePublication422{"Title, description and body are required and must fit their length limits"}
    case Some{Api.ArticleForm{+title, description, body, topics}}:
      Controller.SignedIn{_, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      tags = Text.value_or(topics, "")
      do IO<Api.ArticlePublicationResponse<format>>:
        article <- sql """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return article_saved(format, article)

def action(context: Controller.SignedIn, format: Accept.Representation, input: Api.ArticleForm) -> IO(Api.ArticlePublicationResponse<format>):
  publish(Draft.prepare(input), context, format)
