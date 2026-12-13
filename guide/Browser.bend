import Base
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Static.bend as Static
import bend-web-framework@0.1.0.0/Text.bend as Text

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
