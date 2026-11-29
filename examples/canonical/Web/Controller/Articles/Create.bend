import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Responses.bend as Responses
import ../../../Application/ArticleDraft.bend as Draft

def publish(ok: Bool, context: Controller.SignedIn, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  match ok:
    case False{}: Responses.invalid_article()
    case True{}:
      Controller.SignedIn{database, author, _} = context
      Api.ArticleForm{+title, description, body, topics} = input
      tags = Text.value_or(topics, "")
      do IO<Api.ArticleWriteResponse>:
        article <- sql(database) """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return Responses.article_saved(article)

def action(context: Controller.SignedIn, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  +form = Draft.normalized(input)
  publish(Draft.valid(form), context, form)
