import Base
import ../../Gen/Types.bend as Gen
import ../../Gen/Messages.bend as GenMessages
import ../../Model/Account/Login.bend as Login
import ../../components/AccountFields.bend as Fields
import bend-web-framework@0.1.2.0/Form.bend as Form

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

def email_message(error: Form.Reason<Gen.EmailError, Empty>) -> GenMessages.Message:
  match error:
    case Form.Broken{problem}: Fields.email(problem)
    case Form.Denied{never}: Empty.absurd(GenMessages.Message, never)

def password_message(error: Form.Reason<Gen.CredentialsPasswordError, Login.PasswordError>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Constraint{Gen.CredentialsPasswordTooShort{_}}}: GenMessages.RequiredField{}
    case Form.Denied{Login.InvalidCredentials{}}: GenMessages.InvalidCredentials{}

def message(issue: Gen.LoginIssue<Login.BusinessError>) -> GenMessages.Message:
  match issue:
    case Gen.LoginEmailIssue{reason}: email_message(reason)
    case Gen.LoginPasswordIssue{reason}: password_message(reason)

def login(+locale: GenMessages.Locale, form: Gen.LoginView<Login.BusinessError>) -> Html.Html:
  Gen.LoginView{email, Form.Secret{password}} = form
  <>
    <head><title>{GenMessages.sign_in(locale)}</title></head>
    <section class="mx-auto grid w-full max-w-sm gap-4">
      <h1 class="text-3xl font-semibold">{GenMessages.sign_in(locale)}</h1>
      <p><a href={url("/register")}>{GenMessages.create_account(locale)}</a></p>
      <form data-bwf-form-error="journal-form-error" action={url("/login")} method="post">
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="login-email-label" data-slot="field-label">
              <label for="login-email">{GenMessages.email_label(locale)}</label>
            </ui-field-label>
            <ui-input>
              <input
                data-slot="input"
                id="login-email"
                name="email"
                type="email"
                autocomplete="email"
                aria-describedby="email-feedback"
                hx-post={url("/login")}
                hx-trigger="change"
                hx-headers='{"BWF-Validate":"email"}'
                hx-select="#email-feedback" hx-target="#email-feedback"
                hx-swap="outerHTML" hx-sync="this:replace"
              />
            </ui-input>
            <div id="email-feedback" aria-live="polite">{Fields.field(~Gen.EmailError, ~Empty, ~email_message, locale, "email", email)}</div>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="login-password-label" data-slot="field-label">
              <label for="login-password">{GenMessages.password_label(locale)}</label>
            </ui-field-label>
            <ui-password-input data-slot="password-input">
              <input
                data-slot="password-input-control"
                id="login-password"
                name="password"
                type="password"
                autocomplete="current-password"
              />
              <ui-password-input-toggle class="[&:not(:defined)]:hidden">
                <button
                  data-slot="password-input-toggle"
                  type="button"
                  aria-label={GenMessages.show_password(locale)}
                ></button>
              </ui-password-input-toggle>
            </ui-password-input>
            {Fields.feedback(~Gen.CredentialsPasswordError, ~Login.PasswordError, ~password_message, locale, "password", password)}
          </ui-field>
          <ui-button>
            <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">{GenMessages.sign_in(locale)}</button>
          </ui-button>
        </section>
      </form>
    </section>
  </>

def action(locale: GenMessages.Locale, context: Controller.Context, form: Gen.LoginView<Login.BusinessError>) -> IO(Gen.AccountPageResponse):
  do IO<Gen.AccountPageResponse>:
    return Gen.AccountPage200{login(locale, form)}
