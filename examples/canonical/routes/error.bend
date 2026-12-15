import Base
import ../Gen/Api.bend as GenApi
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Htmx.bend as Htmx

def error() -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      {@Htmx.assets()}
      <title>Journal unavailable</title>
    </head>
    <body>
      <main>
        <h1 class="text-3xl font-semibold">The Journal is temporarily unavailable</h1>
        <p>Try again in a moment.</p>
        <a href={url("/")}>Back to the Journal</a>
      </main>
    </body>
  </html>
