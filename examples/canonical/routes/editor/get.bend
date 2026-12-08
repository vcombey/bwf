import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller
import Bwf.Form as Form
import Bwf.Html as Html
import Bwf.Text as Text

def fields(title: String, description: String, body: String, tags: String) -> Html.Html:
  <section class="grid gap-4">
    <ui-field data-slot="field">
      <ui-field-label id="editor-title-label" data-slot="field-label"><label for="editor-title">Title</label></ui-field-label>
      <ui-input><input data-slot="input" id="editor-title" name="title" type="text" value={title} required /></ui-input>
    </ui-field>
    <ui-field data-slot="field">
      <ui-field-label id="editor-description-label" data-slot="field-label"><label for="editor-description">Description</label></ui-field-label>
      <ui-input><input data-slot="input" id="editor-description" name="description" type="text" value={description} maxlength="1000" required /></ui-input>
    </ui-field>
    <ui-field data-slot="field">
      <ui-field-label id="editor-body-label" data-slot="field-label"><label for="editor-body">Body</label></ui-field-label>
      <ui-textarea><textarea data-slot="textarea" id="editor-body" name="body" rows="12" maxlength="20000" required>{body}</textarea></ui-textarea>
    </ui-field>
    <ui-field data-slot="field">
      <ui-field-label id="editor-tags-label" data-slot="field-label"><label for="editor-tags">Tags</label></ui-field-label>
      <ui-input><input data-slot="input" id="editor-tags" aria-describedby="editor-tags-hint" name="tags" type="text" value={tags} maxlength="1024" /></ui-input>
      <ui-field-description id="editor-tags-hint" data-slot="field-description">Separate each tag with a comma.</ui-field-description>
    </ui-field>
    <ui-button><button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Save article</button></ui-button>
  </section>

def form(article: Maybe<&2, Api.ArticleSlug>, title: String, description: String, body: String, tags: String) -> Html.Html:
  match article:
    case None{}:
      <form data-bwf-form-error="journal-form-error" method="post" action={url("/articles")}>{fields(title, description, body, tags)}</form>
    case Some{slug}:
      <form data-bwf-form-error="journal-form-error" method="post" action={url("/editor/{slug}")}>{fields(title, description, body, tags)}</form>

def document(+heading: String, editor: Html.Html) -> Html.Html:
  <>
    <head><title>{heading}</title></head>
    <section class="mx-auto grid w-full max-w-xl gap-4">
      <h1 class="text-3xl font-semibold">{heading}</h1>
      {editor}
    </section>
  </>

def page(heading: String, article: Maybe<&2, Api.ArticleSlug>, title: String, description: String, body: String, tags: String) -> Html.Html:
  document(heading, form(article, title, description, body, tags))

def invalid(fragment: Bool, +article: Maybe<&2, Api.ArticleSlug>, +values: List<&2, Text.Field>, errors: List<&2, Form.FieldError<Api.ArticleForm>>) -> Html.Html:
  +editor = Form.feedback(~Api.ArticleForm, errors, form(article, Form.submitted(values, "title"), Form.submitted(values, "description"),
    Form.submitted(values, "body"), Form.submitted(values, "tags")))
  Text.choose(Html.Html, fragment, editor, document(Text.choose(String, Maybe.is_some(&2, Api.ArticleSlug, article), "Edit article", "Write an article"), editor))

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  do IO<Api.MemberPageResponse>:
    return Api.MemberPage200{page("Write an article", None{}, "", "", "", "")}
