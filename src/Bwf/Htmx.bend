import Base
import ../../libs/http/Text.bend as Text
import ../../libs/http/Static.bend as Static
import ../../libs/html/Html.bend as Html

def assets() -> Html.Html:
  Html.Fragment{[
    Html.Void{"meta", [Text.Field{"name", "htmx-config"}, Text.Field{"content", "{\"historyRestoreAsHxRequest\":false,\"allowScriptTags\":false,\"defaultSettleDelay\":0}"}]},
    Html.script_defer(Static.asset_path("htmx.min.js")),
    Html.script_module(Static.asset_path("bwf-htmx.mjs"))
  ]}
