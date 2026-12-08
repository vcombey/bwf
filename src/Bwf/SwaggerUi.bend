import Base
import ../../libs/http/Text.bend as Text
import ../../libs/http/Static.bend as Static
import ../../libs/html/Html.bend as Html

def view_with_methods(document: String, methods: List<&2, String>) -> Html.Html:
  Html.Element{"html", [Text.Field{"lang", "en"}], [
    Html.Element{"head", [], [
      Html.Void{"meta", [Text.Field{"charset", "utf-8"}]},
      Html.Void{"meta", [Text.Field{"name", "viewport"}, Text.Field{"content", "width=device-width, initial-scale=1"}]},
      Html.Element{"title", [], [Html.Text{"API documentation"}]},
      Html.Void{"link", [Text.Field{"rel", "stylesheet"}, Text.Field{"href", Static.asset_path("swagger-ui/swagger-ui.css")}]}
    ]},
    Html.Element{"body", [], [
      Html.Element{"div", [Text.Field{"id", "swagger-ui"}, Text.Field{"data-openapi", document}, Text.Field{"data-submit-methods", String.join(methods, " ")}], []},
      Html.script_defer(Static.asset_path("swagger-ui/swagger-ui-bundle.js")),
      Html.script_defer(Static.asset_path("swagger-ui/swagger-ui-init.js"))
    ]}
  ]}

def view(document: String) -> Html.Html:
  view_with_methods(document, [])
