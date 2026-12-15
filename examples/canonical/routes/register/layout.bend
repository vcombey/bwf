import Base
import ../../Gen/Api.bend as GenApi
import ../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

def layout(+locale: GenMessages.Locale, body: Html.Html) -> Html.Html:
  <>
    <head><title>{GenMessages.registration_title(locale)}</title></head>
    <section class="mx-auto grid w-full max-w-sm gap-4">
      <h1 class="text-3xl font-semibold">{GenMessages.registration_title(locale)}</h1>
      <p><a href={url("/login")}>{GenMessages.already_registered(locale)}</a></p>
      {body}
    </section>
  </>
