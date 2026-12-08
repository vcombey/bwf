import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller
import Bwf.Form as Form
import Bwf.Html as Html
import Bwf.Text as Text

def registration_fields(input: Api.Registration) -> Html.Html:
  Api.Registration{username, email, _} = input
  <form data-bwf-form-error="journal-form-error" action={url("/register")} method="post">
    <section class="grid gap-4">
      <ui-field data-slot="field">
        <ui-field-label id="registration-username-label" data-slot="field-label"><label for="registration-username">Username</label></ui-field-label>
        <ui-input><input data-slot="input" id="registration-username" name="username" autocomplete="username" maxlength="64" value={username} required /></ui-input>
      </ui-field>
      <ui-field data-slot="field">
        <ui-field-label id="registration-email-label" data-slot="field-label"><label for="registration-email">Email</label></ui-field-label>
        <ui-input><input data-slot="input" id="registration-email" name="email" type="email" autocomplete="email" value={email} required /></ui-input>
      </ui-field>
      <ui-field data-slot="field" data-bwf-field="true">
        <ui-field-label id="registration-password-label" data-slot="field-label"><label for="registration-password">Password</label></ui-field-label>
        <ui-password-input data-slot="password-input" required>
          <input id="registration-password" data-slot="password-input-control" name="password" type="password" autocomplete="new-password" minlength="8" required />
          <ui-password-input-toggle class="[&:not(:defined)]:hidden"><button data-slot="password-input-toggle" type="button" aria-label="Show password"></button></ui-password-input-toggle>
        </ui-password-input>
        <span data-slot="field-error" data-bwf-field-error="true" hidden></span>
      </ui-field>
      <ui-button><button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Create account</button></ui-button>
    </section>
  </form>

def registration_form(state: Form.State<Api.Registration>) -> Html.Html:
  Form.render(~Api.Registration, state, registration_fields)

def registration_page(form: Html.Html) -> Html.Html:
  <>
    <head><title>Create an account</title></head>
    <section class="mx-auto grid w-full max-w-sm gap-4">
      <h1 class="text-3xl font-semibold">Create an account</h1>
      <p><a href={url("/login")}>Already have an account?</a></p>
      {form}
    </section>
  </>

def action(context: Controller.Context) -> IO(Api.AccountPageResponse):
  do IO<Api.AccountPageResponse>:
    return Api.AccountPage200{registration_page(registration_form(Form.State{Api.Registration{"", "", ""}, []}))}
