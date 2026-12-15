import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Text.bend as Text

def login() -> Html.Html:
  <>
    <head><title>Sign in</title></head>
    <section class="mx-auto grid w-full max-w-sm gap-4">
      <h1 class="text-3xl font-semibold">Sign in</h1>
      <p><a href={url("/register")}>Create an account</a></p>
      <form data-bwf-form-error="journal-form-error" action={url("/login")} method="post">
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="login-email-label" data-slot="field-label">
              <label for="login-email">Email</label>
            </ui-field-label>
            <ui-input>
              <input
                data-slot="input"
                id="login-email"
                name="email"
                type="email"
                autocomplete="email"
              />
            </ui-input>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="login-password-label" data-slot="field-label">
              <label for="login-password">Password</label>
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
                  aria-label="Show password"
                ></button>
              </ui-password-input-toggle>
            </ui-password-input>
          </ui-field>
          <ui-button>
            <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Sign in</button>
          </ui-button>
        </section>
      </form>
    </section>
  </>

def action(context: Controller.Context) -> IO(GenApi.AccountPageResponse):
  do IO<GenApi.AccountPageResponse>:
    return GenApi.AccountPage200{login()}
