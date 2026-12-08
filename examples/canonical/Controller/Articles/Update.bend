import Base
import ../../openapi.yaml as Api
import Bwf.Text as Text
import Bwf.Form as Form
import ../../View/Editor.bsx as Editor
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql
import ../../Model/Article/Draft.bend as Draft

def redirect_article(result: Sql.Outcome(Api.ArticleSlug)) -> Api.ArticleEditResponse:
  match result:
    case Done{slug}: Api.ArticleEdit303{Contract.To{Api.target_article(slug)}}
    case Fail{_}: Api.ArticleEdit500{"Request failed"}

def article_saved(result: Sql.Outcome(Maybe<&2, String>)) -> Api.ArticleEditResponse:
  match result:
    case Done{Some{slug}}: redirect_article(Api.make_ArticleSlug(slug))
    case Done{None{}}: Api.ArticleEdit404{"Article not found or not owned by you"}
    case Fail{_}: Api.ArticleEdit500{"Request failed"}

def rejected(+fragment: Bool, slug: Api.ArticleSlug, values: List<&2,Text.Field>, errors: List<&2,Form.FieldError<Api.ArticleForm>>) -> Api.ArticleEditResponse:
  +view = Editor.invalid(fragment,Some{slug},values,errors)
  Text.choose(Api.ArticleEditResponse,fragment,Api.ArticleEdit422Fragment{view},Api.ArticleEdit422{view})

def update(prepared: Maybe<&2, Api.ArticleForm>, +input: Api.ArticleForm, context: Controller.SignedIn, fragment: Bool, address: Api.ArticleSlug) -> IO(Api.ArticleEditResponse):
  match prepared:
    case None{}:
      do IO<Api.ArticleEditResponse>:
        return rejected(fragment,address,Draft.fields(input),Draft.errors(input))
    case Some{Api.ArticleForm{raw_title, description, body, topics}}:
      Controller.SignedIn{_, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      title = String.trim(Api.encode_ArticleFormTitle(raw_title))
      slug = Api.encode_ArticleSlug(address)
      tags = Text.value_or(topics, "")
      do IO<Api.ArticleEditResponse>:
        article <- sql """
          UPDATE articles SET title = ${title}, description = ${description}, body = ${body},
            tags = journal_tags(${tags}), updated_at = now()
          WHERE slug = ${slug} AND author_id = ${author}
          RETURNING slug
        """
        return article_saved(article)

def action(context: Controller.SignedIn, fragment: Bool, slug: Api.ArticleSlug, submission: Form.Submission<Api.ArticleForm>) -> IO(Api.ArticleEditResponse):
  match submission:
    case Form.Accepted{+input}: update(Draft.prepare(input),input,context,fragment,slug)
    case Form.Rejected{values,errors}:
      do IO<Api.ArticleEditResponse>:
        return rejected(fragment,slug,values,errors)
