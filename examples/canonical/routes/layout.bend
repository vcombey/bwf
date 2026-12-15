import Base
import ../Gen/Api.bend as GenApi
import ../Gen/Messages.bend as GenMessages
import bend-web-framework@0.1.1.0/Alert.bend as Alert
import bend-web-framework@0.1.1.0/AutoRefresh.bend as AutoRefresh
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Htmx.bend as Htmx
import bend-web-framework@0.1.1.0/Static.bend as Static
import bend-web-framework@0.1.1.0/Text.bend as Text

def layout(+locale: GenMessages.Locale, body: Html.Html) -> Html.Html:
  <html lang={GenMessages.locale_code(locale)} hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <title>Bwf / Journal</title>
      <link rel="stylesheet" href={Static.asset_path("app.css")} />
      {@Htmx.assets()}{@AutoRefresh.assets()}{@Html.script_module(Static.asset_path("ui-sdk/web.js"))}{@Html.script_module(Static.asset_path("journal.mjs"))}
    </head>
    <body
      class="mx-auto max-w-5xl bg-(--ui-background) px-4 pb-12 text-(--ui-foreground)"
      hx-history="false"
    >
      <template id="journal-form-error">
        {@Alert.render(Alert.Error{"Request failed. Try again."}, [Text.Field{"data-slot", "field-error"}, Text.Field{"class", "mt-2"}])}
      </template>
      <nav
        lang={GenMessages.locale_code(locale)}
        aria-label={GenMessages.main_navigation(locale)}
        class="flex flex-wrap items-center justify-between gap-3 py-4"
      >
        <a class="text-xl font-semibold" href={url("/")}>Journal</a>
        <div class="flex flex-wrap gap-2">
          <ui-button>
            <a data-slot="button" href={url("/settings")}>{GenMessages.settings(locale)}</a>
          </ui-button>
          <ui-button>
            <a data-slot="button" href={url("/login")}>{GenMessages.sign_in(locale)}</a>
          </ui-button>
          <ui-button>
            <a data-slot="button" href={url("/register")}>{GenMessages.register(locale)}</a>
          </ui-button>
          <ui-button>
            <a data-slot="button" data-variant="solid" href={url("/editor")}>
              {GenMessages.write_article(locale)}
            </a>
          </ui-button>
        </div>
      </nav>
      <ui-separator data-slot="separator" class="block"></ui-separator>
      <main class="grid gap-6 py-6">{body}</main>
    </body>
  </html>
