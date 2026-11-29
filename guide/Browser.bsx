import Base
import ../libs/html/Html.bend as Html
import ../libs/http/Static.bend as Static
import ../libs/http/Text.bend as Text

def header(tab: Html.Html, +path: String, fragment: String, label: String) -> Html.Html:
  <>
    <div class="browser-tabs">
      <span class="browser-lights" aria-hidden="true"></span>
      <span class="browser-tab"><img src={Static.asset_path("singularity/mark.png")} alt="" />{tab}</span>
    </div>
    <div class="browser-toolbar">
      <a class="browser-address" href={path ++ fragment} target="_blank" rel="noopener" aria-label={label}>
        <span class="browser-url">{path}</span><span aria-hidden="true">↗</span>
      </a>
    </div>
  </>
