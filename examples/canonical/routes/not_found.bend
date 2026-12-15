import Base
import ../Gen/Api.bend as GenApi
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Text.bend as Text

def not_found() -> Html.Html:
  <>
    <head><title>Page not found · Journal</title></head>
    <section class="grid gap-3">
      <h1 class="text-3xl font-semibold">Page not found</h1>
      <a href={url("/")}>Back to the Journal</a>
    </section>
  </>
