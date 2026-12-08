import Base
import ../../openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Text as Text
import Bwf.Form as Form
import ../../View/Editor.bsx as Editor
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

def issues(errors: List<&2,Form.FieldError<Api.ArticleForm>>) -> List<&2,Api.FieldIssue>:
  match errors:
    case Nil{}: []
    case Form.FieldError{field,message} <> rest: Api.FieldIssue{field,message} <> issues(rest)

def rejected(format: Accept.Representation, +fragment: Bool, values: List<&2,Text.Field>, errors: List<&2,Form.FieldError<Api.ArticleForm>>) -> Api.ArticlePublicationResponse<format>:
  match format:
    case Accept.Json{}: Api.ArticlePublication422{issues(errors)}
    case Accept.Html{}:
      +view = Editor.invalid(fragment,None{},values,errors)
      Text.choose(Api.ArticlePublicationResponse<Accept.Html{}>,fragment,Api.ArticlePublication422Fragment{view},Api.ArticlePublication422{view})

def publish(prepared: Maybe<&2,Api.ArticleForm>, +input: Api.ArticleForm, context: Controller.SignedIn, format: Accept.Representation, fragment: Bool) -> IO(Api.ArticlePublicationResponse<format>):
  match prepared:
    case None{}:
      do IO<Api.ArticlePublicationResponse<format>>:
        return rejected(format,fragment,Draft.fields(input),Draft.errors(input))
    case Some{Api.ArticleForm{raw_title, description, body, topics}}:
      Controller.SignedIn{_, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      +title = String.trim(Api.encode_ArticleFormTitle(raw_title))
      tags = Text.value_or(topics, "")
      do IO<Api.ArticlePublicationResponse<format>>:
        article <- sql """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return article_saved(format, article)

def action(context: Controller.SignedIn, format: Accept.Representation, fragment: Bool, submission: Form.Submission<Api.ArticleForm>) -> IO(Api.ArticlePublicationResponse<format>):
  match submission:
    case Form.Accepted{+input}: publish(Draft.prepare(input),input,context,format,fragment)
    case Form.Rejected{values,errors}:
      do IO<Api.ArticlePublicationResponse<format>>:
        return rejected(format,fragment,values,errors)
