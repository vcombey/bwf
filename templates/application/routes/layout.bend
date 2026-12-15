import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Htmx.bend as Htmx
import bend-web-framework@0.1.2.0/Static.bend as Static

def layout(body: Html.Html) -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      {@Htmx.assets()}
      <title>__BWF_PROJECT_NAME__</title>
      <link rel="stylesheet" href={Static.asset_path("site.css")} />
    </head>
    <body><main>{body}</main></body>
  </html>
