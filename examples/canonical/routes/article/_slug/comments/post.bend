import Base
import ../../../../Gen/Api.bend as GenApi
import ../../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Accept.bend as Accept
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Form.bend as Form
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Sql.bend as Sql
import bend-web-framework@0.1.1.0/Text.bend as Text

import ../../../../Model/Article/Draft.bend as Draft
import ../get.bend as Show

def BusinessError(field: GenApi.CommentFormField) -> Data:
  Draft.Blank

def comment(value: GenApi.CommentFormBody) -> IO(Result<&2, &2, Draft.Blank, GenApi.CommentFormBody>):
  Draft.trimmed(~GenApi.CommentFormBody, GenApi.make_CommentFormBody(String.trim(GenApi.encode_CommentFormBody(value))))

def validate(context: Controller.SignedIn, slug: GenApi.ArticleSlug, input: GenApi.CommentInput) -> IO(GenApi.CommentValidation(BusinessError)):
  GenApi.fields_Comment(~BusinessError, input, comment)

def message(reason: Form.Reason<GenApi.CommentFormBodyError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{GenApi.CommentFormBodyTooShort{_}}}: GenMessages.EnterComment{}
    case Form.Broken{Form.Constraint{GenApi.CommentFormBodyTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterComment{}

def feedback(locale: GenMessages.Locale, status: Form.Status<GenApi.CommentFormBodyError, Draft.Blank>) -> Html.Html:
  match status:
    case Form.Failed{reason}:
      <span id="error-body" data-bwf-error-for="body" role="alert">
        {GenMessages.translate(locale, message(reason))}
      </span>
    case _: <></>

def editor(locale: GenMessages.Locale, slug: GenApi.ArticleSlug, form: GenApi.CommentView<BusinessError>) -> Html.Html:
  GenApi.CommentView{+field} = form
  Show.comment_submission(slug, Form.value(~GenApi.CommentFormBodyError, ~Draft.Blank, field),
    feedback(locale, Form.status(~GenApi.CommentFormBodyError, ~Draft.Blank, field)))

def comment_response(result: Sql.Integer, live: Bool, slug: GenApi.ArticleSlug) -> GenApi.CommentResponse:
  match result live:
    case Sql.Integer{"0"} _: GenApi.Comment404{"Article or comment not found"}
    case _ True{}: GenApi.Comment204{}
    case _ False{}: GenApi.Comment303{Contract.To{GenApi.target_article(slug)}}

def article_response(response: GenApi.ArticlePageResponse<Accept.Html{}>) -> GenApi.CommentResponse:
  match response:
    case GenApi.ArticlePage200{body}: GenApi.Comment422{body}
    case GenApi.ArticlePage404{message}: GenApi.Comment404{message}
    case _: GenApi.Comment500{"Request failed"}

def rejected_page(context: Controller.SignedIn, slug: GenApi.ArticleSlug, form: Html.Html) -> IO(GenApi.CommentResponse):
  Controller.SignedIn{_, user, _} = context
  do IO<GenApi.CommentResponse>:
    page : GenApi.ArticlePageResponse<Accept.Html{}> <- Show.load_view(Some{Sql.Id{user}}, Accept.Html{}, GenApi.encode_ArticleSlug(slug), Some{form})
    return article_response(page)

def action(context: Controller.SignedIn, fragment: Bool, target: GenApi.ArticleSlug, input: GenApi.CommentForm) -> IO(GenApi.CommentResponse):
  Controller.SignedIn{_, raw_user, _} = context
  GenApi.CommentForm{content} = input
  user = {Sql.Id{raw_user} : Sql.Id<"users">}
  body = GenApi.encode_CommentFormBody(content)
  +slug = target
  address = GenApi.encode_ArticleSlug(slug)
  -R = GenApi.CommentResponse
  Action.run(R, do Action.Task<R, R>:
    result <- sql """
      INSERT INTO
        article_comments (article_id, author_id, body)
      SELECT
        id,
        ${user},
        ${body}
      FROM
        articles
      WHERE
        slug = ${address}
    """
    return comment_response(result, fragment, slug))
