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

def update(prepared: Maybe<&2, Api.ArticleForm>, context: Controller.SignedIn, slug: String) -> IO(Api.ArticleWriteResponse):
  match prepared:
    case None{}:
      do IO<Api.ArticleWriteResponse>:
        return Api.ArticleWrite422{"Title, description and body are required and must fit their length limits"}
    case Some{Api.ArticleForm{title, description, body, topics}}:
      Controller.SignedIn{database, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      tags = Text.value_or(topics, "")
      do IO<Api.ArticleWriteResponse>:
        article <- sql(database) """
          UPDATE articles SET title = ${title}, description = ${description}, body = ${body},
            tags = journal_tags(${tags}), updated_at = now()
          WHERE slug = ${slug} AND author_id = ${author}
          RETURNING slug
        """
        return article_saved(article)

def action(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  update(Draft.prepare(input), context, Api.encode_ArticleSlug(slug))
