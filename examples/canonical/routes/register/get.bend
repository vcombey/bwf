import Base
import ../../Gen/Api.bend as GenApi
import ../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Form.bend as Form
import bend-web-framework@0.1.1.0/Text.bend as Text

import ../../Model/Account/Registration.bend as Account

def username_message(error: Form.Reason<GenApi.AccountUsernameError, Account.UsernameError>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.UsernameInvalid{}
    case Form.Broken{Form.Constraint{GenApi.AccountUsernameMalformed{}}}: GenMessages.UsernameInvalid{}
    case Form.Broken{Form.Constraint{GenApi.AccountUsernameTooShort{n}}}: GenMessages.TooShort{n}
    case Form.Broken{Form.Constraint{GenApi.AccountUsernameTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Account.InvalidName{}}: GenMessages.UsernameInvalid{}
    case Form.Denied{Account.Taken{}}: GenMessages.UsernameTaken{}
    case Form.Denied{Account.CannotCheck{}}: GenMessages.CheckFailed{}

def email_message(error: Form.Reason<GenApi.EmailError, Account.EmailError>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.EmailInvalid{}
    case Form.Broken{Form.Constraint{GenApi.EmailMalformed{}}}: GenMessages.EmailInvalid{}
    case Form.Broken{Form.Constraint{GenApi.EmailTooShort{n}}}: GenMessages.TooShort{n}
    case Form.Broken{Form.Constraint{GenApi.EmailTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Account.InvalidEmail{}}: GenMessages.EmailInvalid{}
    case Form.Denied{Account.EmailTaken{}}: GenMessages.EmailTaken{}

def password_message(error: Form.Reason<GenApi.NewPasswordError, Empty>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{GenApi.NewPasswordTooShort{n}}}: GenMessages.TooShort{n}
    case Form.Broken{Form.Constraint{GenApi.NewPasswordTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{never}: Empty.absurd(GenMessages.Message, never)

def message(issue: GenApi.RegisterIssue<Account.BusinessError>) -> GenMessages.Message:
  match issue:
    case GenApi.RegisterUsernameIssue{reason}: username_message(reason)
    case GenApi.RegisterEmailIssue{reason}: email_message(reason)
    case GenApi.RegisterPasswordIssue{reason}: password_message(reason)

def username_feedback(locale: GenMessages.Locale, status: Form.Status<GenApi.AccountUsernameError, Account.UsernameError>) -> Html.Html:
  match status:
    case Form.Unseen{}: <></>
    case Form.Passed{}: <span class="text-sm text-muted-foreground">{GenMessages.username_available(locale)}</span>
    case Form.Failed{reason}:
      <ui-field-error
        id="error-username"
        data-slot="field-error"
        data-bwf-error-for="username"
        match="true"
        role="alert"
      >
        <strong>{GenMessages.translate(locale, username_message(reason))}</strong>
      </ui-field-error>

def email_feedback(locale: GenMessages.Locale, status: Form.Status<GenApi.EmailError, Account.EmailError>) -> Html.Html:
  match status:
    case Form.Unseen{}: <></>
    case Form.Passed{}: <></>
    case Form.Failed{reason}:
      <ui-field-error
        id="error-email"
        data-slot="field-error"
        data-bwf-error-for="email"
        match="true"
        role="alert"
      >
        {GenMessages.translate(locale, email_message(reason))}
      </ui-field-error>

def password_feedback(locale: GenMessages.Locale, status: Form.Status<GenApi.NewPasswordError, Empty>) -> Html.Html:
  match status:
    case Form.Unseen{}: <></>
    case Form.Passed{}: <></>
    case Form.Failed{reason}:
      <ui-field-error
        id="error-password"
        data-slot="field-error"
        data-bwf-error-for="password"
        match="true"
        role="alert"
      >
        {GenMessages.translate(locale, password_message(reason))}
      </ui-field-error>

def registration_form(+locale: GenMessages.Locale, form: GenApi.RegisterView<Account.BusinessError>) -> Html.Html:
  GenApi.RegisterView{Form.Field{_, username}, Form.Field{_, email}, Form.Secret{password}} = form
  <form data-bwf-form-error="journal-form-error" action={url("/register")} method="post">
    <section class="grid gap-4">
      <ui-field data-slot="field">
        <ui-field-label id="registration-username-label" data-slot="field-label">
          <label for="registration-username">{GenMessages.username_label(locale)}</label>
        </ui-field-label>
        <ui-input>
          <input
            data-slot="input"
            id="registration-username"
            name="username"
            autocomplete="username"
            aria-describedby="username-feedback"
            hx-post={url("/register")}
            hx-trigger="input changed delay:400ms"
            hx-headers='{"BWF-Validate":"username"}'
            hx-select="#username-feedback"
            hx-target="#username-feedback"
            hx-swap="outerHTML"
            hx-sync="this:replace"
          />
        </ui-input>
        <div id="username-feedback" aria-live="polite">{username_feedback(locale,username)}</div>
      </ui-field>
      <ui-field data-slot="field">
        <ui-field-label id="registration-email-label" data-slot="field-label">
          <label for="registration-email">{GenMessages.email_label(locale)}</label>
        </ui-field-label>
        <ui-input>
          <input
            data-slot="input"
            id="registration-email"
            name="email"
            type="email"
            autocomplete="email"
            aria-describedby="email-feedback"
            hx-post={url("/register")}
            hx-trigger="blur"
            hx-headers='{"BWF-Validate":"email"}'
            hx-select="#email-feedback"
            hx-target="#email-feedback"
            hx-swap="outerHTML"
            hx-sync="this:replace"
          />
        </ui-input>
        <div id="email-feedback" aria-live="polite">{email_feedback(locale,email)}</div>
      </ui-field>
      <ui-field data-slot="field">
        <ui-field-label id="registration-password-label" data-slot="field-label">
          <label for="registration-password">{GenMessages.password_label(locale)}</label>
        </ui-field-label>
        <ui-password-input data-slot="password-input">
          <input
            id="registration-password"
            data-slot="password-input-control"
            name="password"
            type="password"
            autocomplete="new-password"
          />
          <ui-password-input-toggle class="[&:not(:defined)]:hidden">
            <button
              data-slot="password-input-toggle"
              type="button"
              aria-label={GenMessages.show_password(locale)}
            ></button>
          </ui-password-input-toggle>
        </ui-password-input>
        {password_feedback(locale,password)}
      </ui-field>
      <ui-button>
        <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">
          {GenMessages.create_account(locale)}
        </button>
      </ui-button>
    </section>
  </form>

def action(locale: GenMessages.Locale, context: Controller.Context) -> IO(GenApi.AccountPageResponse):
  do IO<GenApi.AccountPageResponse>:
    return GenApi.AccountPage200{registration_form(locale, GenApi.empty_Register(~Account.BusinessError))}
