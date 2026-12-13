import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Accept.bend as Accept
import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Form.bend as Form
import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Sql.bend as Sql

import ../editor/get.bend as Editor
import ../../Model/Article/Draft.bend as Draft

def created(format: Accept.Representation, result: Sql.Outcome(GenApi.ArticleSlug)) -> GenApi.ArticlePublicationResponse<format>:
  match format result:
    case Accept.Json{} Done{slug}: GenApi.ArticlePublication201{GenApi.PublishedArticle{GenApi.encode_ArticleSlug(slug)}}
    case Accept.Html{} Done{slug}: GenApi.ArticlePublication303{Contract.To{GenApi.target_article(slug)}}
    case _ Fail{_}: GenApi.ArticlePublication500{"Request failed"}

def article_saved(format: Accept.Representation, result: Sql.Outcome(Maybe<&2, String>)) -> GenApi.ArticlePublicationResponse<format>:
  match result:
    case Done{Some{slug}}: created(format, GenApi.make_ArticleSlug(slug))
    case _: GenApi.ArticlePublication500{"Article insert did not return a slug"}

def issues(errors: List<&2,Form.FieldError<GenApi.ArticleForm>>) -> List<&2,GenApi.FieldIssue>:
  match errors:
    case Nil{}: []
    case Form.FieldError{field,message} <> rest: GenApi.FieldIssue{field,message} <> issues(rest)

def rejected(format: Accept.Representation, +fragment: Bool, values: List<&2,Text.Field>, errors: List<&2,Form.FieldError<GenApi.ArticleForm>>) -> GenApi.ArticlePublicationResponse<format>:
  match format:
    case Accept.Json{}: GenApi.ArticlePublication422{issues(errors)}
    case Accept.Html{}:
      +view = Editor.invalid(fragment,None{},values,errors)
      Text.choose(GenApi.ArticlePublicationResponse<Accept.Html{}>,fragment,GenApi.ArticlePublication422Fragment{view},GenApi.ArticlePublication422{view})

def publish(prepared: Maybe<&2,GenApi.ArticleForm>, +input: GenApi.ArticleForm, context: Controller.SignedIn, format: Accept.Representation, fragment: Bool) -> IO(GenApi.ArticlePublicationResponse<format>):
  match prepared:
    case None{}:
      do IO<GenApi.ArticlePublicationResponse<format>>:
        return rejected(format,fragment,Draft.fields(input),Draft.errors(input))
    case Some{GenApi.ArticleForm{raw_title, description, body, topics}}:
      Controller.SignedIn{_, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      +title = String.trim(GenApi.encode_ArticleFormTitle(raw_title))
      tags = Text.value_or(topics, "")
      do IO<GenApi.ArticlePublicationResponse<format>>:
        article <- sql """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return article_saved(format, article)

def action(context: Controller.SignedIn, format: Accept.Representation, fragment: Bool, submission: Form.Submission<GenApi.ArticleForm>) -> IO(GenApi.ArticlePublicationResponse<format>):
  match submission:
    case Form.Accepted{+input}: publish(Draft.prepare(input),input,context,format,fragment)
    case Form.Rejected{values,errors}:
      do IO<GenApi.ArticlePublicationResponse<format>>:
        return rejected(format,fragment,values,errors)
