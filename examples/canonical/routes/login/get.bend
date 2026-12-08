import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller
import Bwf.Html as Html
import Bwf.Text as Text

def login() -> Html.Html:
  <>
    <head><title>Sign in</title></head>
    <section class="mx-auto grid w-full max-w-sm gap-4">
      <h1 class="text-3xl font-semibold">Sign in</h1>
      <p><a href={url("/register")}>Create an account</a></p>
      <form data-bwf-form-error="journal-form-error" action={url("/login")} method="post">
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="login-email-label" data-slot="field-label"><label for="login-email">Email</label></ui-field-label>
            <ui-input><input data-slot="input" id="login-email" name="email" type="email" autocomplete="email" required /></ui-input>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="login-password-label" data-slot="field-label"><label for="login-password">Password</label></ui-field-label>
            <ui-password-input data-slot="password-input" required>
              <input data-slot="password-input-control" id="login-password" name="password" type="password" autocomplete="current-password" required />
              <ui-password-input-toggle class="[&:not(:defined)]:hidden"><button data-slot="password-input-toggle" type="button" aria-label="Show password"></button></ui-password-input-toggle>
            </ui-password-input>
          </ui-field>
          <ui-button><button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Sign in</button></ui-button>
        </section>
      </form>
    </section>
  </>

def action(context: Controller.Context) -> IO(Api.AccountPageResponse):
  do IO<Api.AccountPageResponse>:
    return Api.AccountPage200{login()}
