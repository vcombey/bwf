import Base
import ../../openapi.yaml as Api
import Bwf.Text as Text
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql
import ../../Model/Article/Draft.bend as Draft

def redirect_article(result: Sql.Outcome(Api.ArticleSlug)) -> Api.ArticleWriteResponse:
  match result:
    case Done{slug}: Api.ArticleWrite303{Contract.To{Api.target_article(slug)}}
    case Fail{_}: Api.ArticleWrite500{"Request failed"}

def article_saved(result: Sql.Outcome(Maybe<&2, String>)) -> Api.ArticleWriteResponse:
  match result:
    case Done{Some{slug}}: redirect_article(Api.make_ArticleSlug(slug))
    case Done{None{}}: Api.ArticleWrite404{"Article not found or not owned by you"}
    case Fail{_}: Api.ArticleWrite500{"Request failed"}

def publish(prepared: Maybe<&2, Api.ArticleForm>, context: Controller.SignedIn) -> IO(Api.ArticleWriteResponse):
  match prepared:
    case None{}:
      do IO<Api.ArticleWriteResponse>:
        return Api.ArticleWrite422{"Title, description and body are required and must fit their length limits"}
    case Some{Api.ArticleForm{+title, description, body, topics}}:
      Controller.SignedIn{database, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      tags = Text.value_or(topics, "")
      do IO<Api.ArticleWriteResponse>:
        article <- sql(database) """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return article_saved(article)

def action(context: Controller.SignedIn, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  publish(Draft.prepare(input), context)
