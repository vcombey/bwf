import Base
import ../../../../Gen/Types.bend as Gen
import ../../../../Gen/Messages.bend as GenMessages
import ../../../../Model/Article/Draft.bend as Draft

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

def comment_message(reason: Form.Reason<Gen.CommentFormBodyError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.CommentFormBodyTooShort{_}}}: GenMessages.EnterComment{}
    case Form.Broken{Form.Constraint{Gen.CommentFormBodyTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterComment{}

def comment_error(locale: GenMessages.Locale, status: Form.Status<Gen.CommentFormBodyError, Draft.Blank>) -> Maybe<&2, String>:
  match status:
    case Form.Failed{reason}: Some{GenMessages.translate(locale, comment_message(reason))}
    case _: None{}

def action(locale: GenMessages.Locale, context: Controller.SignedIn, +slug: Gen.ArticleSlug,
           form: Gen.CommentView<Draft.CommentBusinessError>) -> IO(Gen.CommentPageResponse):
  Gen.CommentView{+field} = form
  Form.Field{_, status} = field
  +error = comment_error(locale, status)
  do IO<Gen.CommentPageResponse>:
    return Gen.CommentPage200{<>
      <head><title>Write a comment</title></head>
      <a href={url("/article/{slug}")}>Back to article</a>
      <form
        id="comment-form"
        hx-push-url="false"
        hx-target="this"
        hx-swap="none"
        data-bwf-form-error="journal-form-error"
        data-bwf-clear-on-204="body"
        method="post"
        action={url("/article/{slug}/comments")}
      >
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="article-body-label" data-slot="field-label">
              <label for="article-body">Write a comment</label>
            </ui-field-label>
            <ui-textarea><textarea data-slot="textarea" id="article-body" name="body" rows="3">{Form.value(~Gen.CommentFormBodyError, ~Draft.Blank, field)}</textarea></ui-textarea>
            {@Text.choose(Html.Html, Maybe.is_none(&2, String, error), <></>,
              <ui-field-error id="error-body" data-slot="field-error" data-bwf-error-for="body" match="true" role="alert">
                {Text.value_or(error, "")}
              </ui-field-error>)}
          </ui-field>
          <ui-button>
            <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Post comment</button>
          </ui-button>
        </section>
      </form>
    </>}
