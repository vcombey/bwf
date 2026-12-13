import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Action.bend as Action
import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Form.bend as Form
import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Sql.bend as Sql

import ../get.bend as Editor
import ../../../Model/Article/Draft.bend as Draft

def article_saved(slug: GenApi.ArticleSlug, saved: Maybe<&2, String>) -> GenApi.ArticleEditResponse:
  match saved:
    case None{}: GenApi.ArticleEdit404{"Article not found or not owned by you"}
    case Some{_}: GenApi.ArticleEdit303{Contract.To{GenApi.target_article(slug)}}

def rejected(+fragment: Bool, slug: GenApi.ArticleSlug, values: List<&2,Text.Field>, errors: List<&2,Form.FieldError<GenApi.ArticleForm>>) -> GenApi.ArticleEditResponse:
  +view = Editor.invalid(fragment,Some{slug},values,errors)
  Text.choose(GenApi.ArticleEditResponse,fragment,GenApi.ArticleEdit422Fragment{view},GenApi.ArticleEdit422{view})

def update(prepared: Maybe<&2, GenApi.ArticleForm>, +input: GenApi.ArticleForm, context: Controller.SignedIn, fragment: Bool, +address: GenApi.ArticleSlug) -> IO(GenApi.ArticleEditResponse):
  match prepared:
    case None{}:
      do IO<GenApi.ArticleEditResponse>:
        return rejected(fragment,address,Draft.fields(input),Draft.errors(input))
    case Some{GenApi.ArticleForm{raw_title, description, body, topics}}:
      Controller.SignedIn{_, raw_user, _} = context
      +author = {Sql.Id{raw_user} : Sql.Id<"users">}
      title = String.trim(GenApi.encode_ArticleFormTitle(raw_title))
      slug = GenApi.encode_ArticleSlug(address)
      tags = Text.value_or(topics, "")
      -R = GenApi.ArticleEditResponse
      -Saved = Maybe<&2, String>
      attempt = GenApi.attempt_ArticleEdit(Saved)
      Action.run(R, do Action.Task<R, R>:
        saved : Saved <- attempt(sql """
          UPDATE articles SET title = ${title}, description = ${description}, body = ${body},
            tags = journal_tags(${tags}), updated_at = now()
          WHERE slug = ${slug} AND author_id = ${author}
          RETURNING slug
        """)
        return article_saved(address, saved))

def action(context: Controller.SignedIn, fragment: Bool, slug: GenApi.ArticleSlug, submission: Form.Submission<GenApi.ArticleForm>) -> IO(GenApi.ArticleEditResponse):
  match submission:
    case Form.Accepted{+input}: update(Draft.prepare(input),input,context,fragment,slug)
    case Form.Rejected{values,errors}:
      do IO<GenApi.ArticleEditResponse>:
        return rejected(fragment,slug,values,errors)
