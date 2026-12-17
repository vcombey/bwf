import Base
import ../../../../Gen.bend as Gen
import ../../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../../../../Model/Article/Draft.bend as Draft
import ../get.bend as Show

def BusinessError(field: Gen.CommentFormField) -> Data:
  Draft.Blank

def comment(value: Gen.CommentFormBody) -> IO(Result<&2, &2, Draft.Blank, Gen.CommentFormBody>):
  Draft.trimmed(~Gen.CommentFormBody, Gen.make_CommentFormBody(String.trim(Gen.encode_CommentFormBody(value))))

def validate(context: Controller.SignedIn, slug: Gen.ArticleSlug, input: Gen.CommentInput) -> IO(Gen.CommentValidation(BusinessError)):
  Gen.fields_Comment(~BusinessError, input, comment)

def message(reason: Form.Reason<Gen.CommentFormBodyError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.CommentFormBodyTooShort{_}}}: GenMessages.EnterComment{}
    case Form.Broken{Form.Constraint{Gen.CommentFormBodyTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterComment{}

def feedback(locale: GenMessages.Locale, status: Form.Status<Gen.CommentFormBodyError, Draft.Blank>) -> Html.Html:
  match status:
    case Form.Failed{reason}:
      <span id="error-body" data-bwf-error-for="body" role="alert">
        {GenMessages.translate(locale, message(reason))}
      </span>
    case _: <></>

def editor(locale: GenMessages.Locale, slug: Gen.ArticleSlug, form: Gen.CommentView<BusinessError>) -> Html.Html:
  Gen.CommentView{+field} = form
  Show.comment_submission(slug, Form.value(~Gen.CommentFormBodyError, ~Draft.Blank, field),
    feedback(locale, Form.status(~Gen.CommentFormBodyError, ~Draft.Blank, field)))

def article_response(response: Gen.ArticlePageResponse<Accept.Html{}>) -> Gen.CommentResponse:
  match response:
    case Gen.ArticlePage200{body}: Gen.Comment422{body}
    case Gen.ArticlePage404{}: Gen.Comment404{}
    case _: Gen.Comment500{}

def rejected_page(context: Controller.SignedIn, slug: Gen.ArticleSlug, form: Html.Html) -> IO(Gen.CommentResponse):
  Controller.SignedIn{_, user, _} = context
  do IO<Gen.CommentResponse>:
    page : Gen.ArticlePageResponse<Accept.Html{}> <- Show.load_view(Some{user}, Accept.Html{}, slug, Some{form})
    return article_response(page)

def action(context: Controller.SignedIn, slug: Gen.ArticleSlug, input: Gen.CommentForm) -> Action.Task<Gen.CommentResponse>:
  Controller.SignedIn{_, author, _} = context
  Gen.CommentForm{body} = input
  do Action.Task:
    _ <- sql """
      INSERT INTO article_comments (article_id, author_id, body)
      SELECT id, ${author}, ${body} FROM articles WHERE slug = ${slug}
      RETURNING id
    """
    return Gen.Comment204{}
