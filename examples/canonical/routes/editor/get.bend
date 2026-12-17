import Base
import ../../Gen/Types.bend as Gen
import ../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../../Model/Article/Draft.bend as Draft

def title_message(reason: Form.Reason<Gen.ArticleFormTitleError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormTitleTooShort{_}}}: GenMessages.EnterTitle{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormTitleTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterTitle{}

def description_message(reason: Form.Reason<Gen.ArticleFormDescriptionError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormDescriptionTooShort{_}}}: GenMessages.EnterDescription{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormDescriptionTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterDescription{}

def body_message(reason: Form.Reason<Gen.ArticleFormBodyError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormBodyTooShort{_}}}: GenMessages.EnterBody{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormBodyTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterBody{}

def tags_message(reason: Form.Reason<Gen.ArticleFormTagsError, Empty>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.ArticleFormTagsTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{never}: Empty.absurd(GenMessages.Message, never)

def feedback(~X: Data, ~E: Data, ~message: Form.Reason<X, E> -> GenMessages.Message,
  locale: GenMessages.Locale, +name: String, field: Form.Field<X, E>) -> Html.Html:
  Form.Field{_, status} = field
  match status:
    case Form.Failed{reason}:
      <ui-field-error
        id={"error-" ++ name}
        data-slot="field-error"
        data-bwf-error-for={name}
        match="true"
        role="alert"
      >
        {GenMessages.translate(locale, message(reason))}
      </ui-field-error>
    case _: <></>

def fields(+locale: GenMessages.Locale, +title: Form.Field<Gen.ArticleFormTitleError, Draft.Blank>,
  +description: Form.Field<Gen.ArticleFormDescriptionError, Draft.Blank>,
  +body: Form.Field<Gen.ArticleFormBodyError, Draft.Blank>, +tags: Form.Field<Gen.ArticleFormTagsError, Empty>) -> Html.Html:
  <section class="grid gap-4">
    <ui-field data-slot="field">
      <ui-field-label id="editor-title-label" data-slot="field-label"><label for="editor-title">Title</label></ui-field-label>
      <ui-input>
        <input
          data-slot="input"
          id="editor-title"
          name="title"
          type="text"
          value={Form.value(~Gen.ArticleFormTitleError, ~Draft.Blank, title)}
        />
      </ui-input>
      {feedback(~Gen.ArticleFormTitleError, ~Draft.Blank, ~title_message, locale, "title", title)}
    </ui-field>
    <ui-field data-slot="field">
      <ui-field-label id="editor-description-label" data-slot="field-label">
        <label for="editor-description">Description</label>
      </ui-field-label>
      <ui-input>
        <input
          data-slot="input"
          id="editor-description"
          name="description"
          type="text"
          value={Form.value(~Gen.ArticleFormDescriptionError, ~Draft.Blank, description)}
        />
      </ui-input>
      {feedback(~Gen.ArticleFormDescriptionError, ~Draft.Blank, ~description_message, locale, "description", description)}
    </ui-field>
    <ui-field data-slot="field">
      <ui-field-label id="editor-body-label" data-slot="field-label"><label for="editor-body">Body</label></ui-field-label>
      <ui-textarea>
        <textarea data-slot="textarea" id="editor-body" name="body" rows="12">
          {Form.value(~Gen.ArticleFormBodyError, ~Draft.Blank, body)}
        </textarea>
      </ui-textarea>
      {feedback(~Gen.ArticleFormBodyError, ~Draft.Blank, ~body_message, locale, "body", body)}
    </ui-field>
    <ui-field data-slot="field">
      <ui-field-label id="editor-tags-label" data-slot="field-label"><label for="editor-tags">Tags</label></ui-field-label>
      <ui-input>
        <input
          data-slot="input"
          id="editor-tags"
          aria-describedby="editor-tags-hint"
          name="tags"
          type="text"
          value={Form.value(~Gen.ArticleFormTagsError, ~Empty, tags)}
        />
      </ui-input>
      <ui-field-description id="editor-tags-hint" data-slot="field-description">Separate each tag with a comma.</ui-field-description>
      {feedback(~Gen.ArticleFormTagsError, ~Empty, ~tags_message, locale, "tags", tags)}
    </ui-field>
    <ui-button>
      <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Save article</button>
    </ui-button>
  </section>

def document(+heading: String, editor: Html.Html) -> Html.Html:
  <>
    <head><title>{heading}</title></head>
    <section class="mx-auto grid w-full max-w-xl gap-4">
      <h1 class="text-3xl font-semibold">{heading}</h1>
      {editor}
    </section>
  </>

def page(locale: GenMessages.Locale, article: Maybe<&2, Gen.ArticleSlug>,
  title: Form.Field<Gen.ArticleFormTitleError, Draft.Blank>,
  description: Form.Field<Gen.ArticleFormDescriptionError, Draft.Blank>,
  body: Form.Field<Gen.ArticleFormBodyError, Draft.Blank>, tags: Form.Field<Gen.ArticleFormTagsError, Empty>) -> Html.Html:
  match article:
    case None{}:
      document("Write an article", <form data-bwf-form-error="journal-form-error" method="post" action={url("/articles")}>
        {fields(locale, title, description, body, tags)}
      </form>)
    case Some{slug}:
      document("Edit article", <form data-bwf-form-error="journal-form-error" method="post" action={url("/editor/{slug}")}>
        {fields(locale, title, description, body, tags)}
      </form>)

def action(locale: GenMessages.Locale, context: Controller.SignedIn) -> IO(Gen.MemberPageResponse):
  do IO<Gen.MemberPageResponse>:
    return Gen.MemberPage200{page(locale, None{}, Form.Field{[], Form.Unseen{}}, Form.Field{[], Form.Unseen{}},
      Form.Field{[], Form.Unseen{}}, Form.Field{[], Form.Unseen{}})}
