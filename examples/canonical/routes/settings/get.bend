import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Sql.bend as Sql
import bend-web-framework@0.1.1.0/Text.bend as Text

def settings_page(profile: GenApi.AccountSettings) -> Html.Html:
  GenApi.AccountSettings{username, email, bio, image} = profile
  <>
    <head><title>Settings</title></head>
    <section class="mx-auto grid w-full max-w-xl gap-4">
      <h1 class="text-3xl font-semibold">Settings</h1>
      <form data-bwf-form-error="journal-form-error" action={url("/settings")} method="post">
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="settings-image-label" data-slot="field-label">
              <label for="settings-image">Profile image URL</label>
            </ui-field-label>
            <ui-input>
              <input data-slot="input" id="settings-image" name="image" type="url" value={image} />
            </ui-input>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-username-label" data-slot="field-label">
              <label for="settings-username">Username</label>
            </ui-field-label>
            <ui-input>
              <input data-slot="input" id="settings-username" name="username" value={username} />
            </ui-input>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-bio-label" data-slot="field-label">
              <label for="settings-bio">Bio</label>
            </ui-field-label>
            <ui-textarea><textarea data-slot="textarea" id="settings-bio" name="bio" rows="4">{bio}</textarea></ui-textarea>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-email-label" data-slot="field-label">
              <label for="settings-email">Email</label>
            </ui-field-label>
            <ui-input>
              <input data-slot="input" id="settings-email" name="email" type="email" value={email} />
            </ui-input>
          </ui-field>
          <ui-field data-slot="field">
            <ui-field-label id="settings-password-label" data-slot="field-label">
              <label for="settings-password">New password</label>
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
                  aria-label="Show password"
                ></button>
              </ui-password-input-toggle>
            </ui-password-input>
            <ui-field-description id="settings-password-hint" data-slot="field-description">Leave blank to keep your password.</ui-field-description>
          </ui-field>
          <ui-button>
            <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Save settings</button>
          </ui-button>
        </section>
      </form>
      <form data-bwf-form-error="journal-form-error" action={url("/logout")} method="post">
        <ui-button><button data-slot="button" type="submit">Sign out</button></ui-button>
      </form>
    </section>
  </>

def page(account: Sql.Outcome(Maybe<&2, GenApi.AccountSettings>)) -> GenApi.MemberPageResponse:
  match account:
    case Done{Some{profile}}: GenApi.MemberPage200{settings_page(profile)}
    case _: GenApi.MemberPage500{"Request failed"}

def action(context: Controller.SignedIn) -> IO(GenApi.MemberPageResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  do IO<GenApi.MemberPageResponse>:
    profile <- sql as GenApi.AccountSettings """
      SELECT
        username,
        email,
        COALESCE(bio, '') AS bio,
        COALESCE(image, '') AS image
      FROM
        users
      WHERE
        id = ${user}
    """
    return page(profile)
