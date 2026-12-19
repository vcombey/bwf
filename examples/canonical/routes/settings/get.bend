import Base
import ../../Gen/Types.bend as Gen
import ../../Gen/Messages.bend as GenMessages
import ../../components/AccountFields.bend as Fields
import bend-web-framework@0.1.2.0/Form.bend as Form

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../../Model/Account/Settings.bend as Settings

def username_message(error: Form.Reason<Gen.AccountUsernameError, Settings.UsernameError>) -> GenMessages.Message:
  match error:
    case Form.Broken{problem}: Fields.username(problem)
    case Form.Denied{Settings.InvalidName{}}: GenMessages.UsernameInvalid{}
    case Form.Denied{Settings.Taken{}}: GenMessages.UsernameTaken{}
    case Form.Denied{Settings.NameCheckFailed{}}: GenMessages.CheckFailed{}

def email_message(error: Form.Reason<Gen.EmailError, Settings.EmailError>) -> GenMessages.Message:
  match error:
    case Form.Broken{problem}: Fields.email(problem)
    case Form.Denied{Settings.InvalidEmail{}}: GenMessages.EmailInvalid{}
    case Form.Denied{Settings.EmailTaken{}}: GenMessages.EmailTaken{}
    case Form.Denied{Settings.EmailCheckFailed{}}: GenMessages.CheckFailed{}

def image_message(error: Form.Reason<Gen.ProfileImageError, Settings.ImageError>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.ImageInvalid{}
    case Form.Broken{Form.Constraint{Gen.ProfileImageTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Settings.InvalidImage{}}: GenMessages.ImageInvalid{}

def bio_message(error: Form.Reason<Gen.BioError, Empty>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.BioTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{never}: Empty.absurd(GenMessages.Message, never)

def message(issue: Gen.SaveSettingsIssue<Settings.BusinessError>) -> GenMessages.Message:
  match issue:
    case Gen.SaveSettingsUsernameIssue{reason}: username_message(reason)
    case Gen.SaveSettingsEmailIssue{reason}: email_message(reason)
    case Gen.SaveSettingsBioIssue{reason}: bio_message(reason)
    case Gen.SaveSettingsImageIssue{reason}: image_message(reason)
    case Gen.SaveSettingsPasswordIssue{reason}: Fields.new_password(reason)

def settings_page(+locale: GenMessages.Locale, form: Gen.SaveSettingsView<Settings.BusinessError>) -> Html.Html:
  Gen.SaveSettingsView{+username, +email, +bio, +image, Form.Secret{password}} = form
  <>
    <head><title>{GenMessages.settings(locale)}</title></head>
    <section class="mx-auto grid w-full max-w-xl gap-4">
      <h1 class="text-3xl font-semibold">{GenMessages.settings(locale)}</h1>
      <form data-bwf-form-error="journal-form-error" action={url("/settings")} method="post">
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="settings-image-label" data-slot="field-label">
              <label for="settings-image">{GenMessages.profile_image(locale)}</label>
            </ui-field-label>
            <ui-input>
              <input data-slot="input" id="settings-image" name="image" type="url"
                value={Form.value(~Gen.ProfileImageError, ~Settings.ImageError, image)}
                aria-describedby="image-feedback"
                hx-post={url("/settings")}
                hx-trigger="change"
                hx-headers='{"BWF-Validate":"image"}'
                hx-select="#image-feedback" hx-target="#image-feedback"
                hx-swap="outerHTML" hx-sync="this:replace"
              />
            </ui-input>
            <div id="image-feedback" aria-live="polite">
              {Fields.field(~Gen.ProfileImageError, ~Settings.ImageError, ~image_message, locale, "image", image)}
            </div>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-username-label" data-slot="field-label">
              <label for="settings-username">{GenMessages.username_label(locale)}</label>
            </ui-field-label>
            <ui-input>
              <input data-slot="input" id="settings-username" name="username"
                value={Form.value(~Gen.AccountUsernameError, ~Settings.UsernameError, username)}
                aria-describedby="username-feedback"
                hx-post={url("/settings")}
                hx-trigger="change"
                hx-headers='{"BWF-Validate":"username"}'
                hx-select="#username-feedback" hx-target="#username-feedback"
                hx-swap="outerHTML" hx-sync="this:replace"
              />
            </ui-input>
            <div id="username-feedback" aria-live="polite">
              {Fields.field(~Gen.AccountUsernameError, ~Settings.UsernameError, ~username_message, locale, "username", username)}
            </div>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-bio-label" data-slot="field-label">
              <label for="settings-bio">{GenMessages.bio_label(locale)}</label>
            </ui-field-label>
            <ui-textarea><textarea data-slot="textarea" id="settings-bio" name="bio" rows="4">{Form.value(~Gen.BioError, ~Empty, bio)}</textarea></ui-textarea>
            {Fields.field(~Gen.BioError, ~Empty, ~bio_message, locale, "bio", bio)}
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-email-label" data-slot="field-label">
              <label for="settings-email">{GenMessages.email_label(locale)}</label>
            </ui-field-label>
            <ui-input>
              <input data-slot="input" id="settings-email" name="email" type="email"
                value={Form.value(~Gen.EmailError, ~Settings.EmailError, email)}
                aria-describedby="email-feedback"
                hx-post={url("/settings")}
                hx-trigger="change"
                hx-headers='{"BWF-Validate":"email"}'
                hx-select="#email-feedback" hx-target="#email-feedback"
                hx-swap="outerHTML" hx-sync="this:replace"
              />
            </ui-input>
            <div id="email-feedback" aria-live="polite">
              {Fields.field(~Gen.EmailError, ~Settings.EmailError, ~email_message, locale, "email", email)}
            </div>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-password-label" data-slot="field-label">
              <label for="settings-password">{GenMessages.new_password(locale)}</label>
            </ui-field-label>
            <ui-password-input data-slot="password-input">
              <input
                data-slot="password-input-control"
                id="settings-password"
                aria-describedby="settings-password-hint"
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
            <ui-field-description id="settings-password-hint" data-slot="field-description">{GenMessages.password_hint(locale)}</ui-field-description>
            {Fields.feedback(~Gen.NewPasswordError, ~Empty, ~Fields.new_password, locale, "password", password)}
          </ui-field>
          <ui-button>
            <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">{GenMessages.save_settings(locale)}</button>
          </ui-button>
        </section>
      </form>
      <form data-bwf-form-error="journal-form-error" action={url("/logout")} method="post">
        <ui-button><button data-slot="button" type="submit">{GenMessages.sign_out(locale)}</button></ui-button>
      </form>
    </section>
  </>

def page(locale: GenMessages.Locale, account: Sql.Outcome(Maybe<&2, Gen.AccountSettings>), form: Gen.SaveSettingsView<Settings.BusinessError>) -> Gen.MemberPageResponse:
  match account:
    case Done{Some{Gen.AccountSettings{Gen.Username{username, _}, Gen.UserEmail{email, _}, bio, image}}}:
      defaults : Gen.SaveSettingsValues = Gen.SaveSettingsValues{[username], [email], [bio], [image]}
      Gen.MemberPage200{settings_page(locale, Gen.prefill_SaveSettings(~Settings.BusinessError, form, defaults))}
    case _: Gen.MemberPage500{}

def action(locale: GenMessages.Locale, context: Controller.SignedIn, form: Gen.SaveSettingsView<Settings.BusinessError>) -> IO(Gen.MemberPageResponse):
  Controller.SignedIn{_, user, _} = context
  do IO<Gen.MemberPageResponse>:
    profile <- sql as Gen.AccountSettings """
      SELECT username, email, COALESCE(bio, '') AS bio, COALESCE(image, '') AS image
      FROM users
      WHERE id = ${user}
    """
    return page(locale, profile, form)
