import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Responses.bend as Responses
import ../../../Application/ArticleDraft.bend as Draft

def edit_valid(ok: Bool, context: Controller.SignedIn, slug: String, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  match ok:
    case False{}: Responses.invalid_article()
    case True{}:
      Controller.SignedIn{database, author, _} = context
      Api.ArticleForm{title, description, body, topics} = input
      tags = Text.value_or(topics, "")
      do IO<Api.ArticleWriteResponse>:
        article <- sql(database) """
          UPDATE articles SET title = ${title}, description = ${description}, body = ${body},
            tags = journal_tags(${tags}), updated_at = now()
          WHERE slug = ${slug} AND author_id = ${author}
          RETURNING slug
        """
        return Responses.article_saved(article)

def action(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  +form = Draft.normalized(input)
  edit_valid(Draft.valid(form), context, Api.encode_ArticleSlug(slug), form)
