import Base
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Static.bend as Static
import bend-web-framework@0.1.0.0/Text.bend as Text
import ./Guide.openapi.yaml as Api

def section() -> Html.Html:
  <section id="code" aria-labelledby="code-title">
    <div class="wrap">
      <div class="source-heading">
        <div>
          <p>Code explorer</p>
          <h2 id="code-title">Inside <em>Journal.</em></h2>
        </div>
        <a class="point-link" href={Api.url_chapter(Api.ChapterSlugSegment{"journal", Unit{}})}>Read the tutorial</a>
        <a class="button button-secondary" hx-boost="false" download="journal.tar.gz" href={Static.asset_path("singularity/journal.tar.gz")}>Download source ↓</a>
      </div>
      <div class="source-browser" hx-boost="false">
        <div class="source-tours" role="group" aria-label="Jump to a feature"></div>
        <div class="source-workspace">
          <aside id="source-files" aria-label="Journal files">
            <input type="search" placeholder="Find files or code" aria-label="Find files or code" />
            <div class="source-tree"></div>
          </aside>
          <div class="source-editor">
            <div class="source-bar">
              <button type="button" class="source-toggle" aria-controls="source-files" aria-expanded="false">Files</button>
              <strong class="source-path"></strong>
              <button type="button" class="source-wrap" aria-pressed="true">Wrap</button>
              <button type="button" class="source-copy">Copy</button>
              <button type="button" class="source-link">Link</button>
            </div>
            <pre class="wrapped" tabindex="0" aria-label="Journal source code"><code>Loading Journal…</code></pre>
            <div class="source-note">
              <div aria-live="polite"><strong></strong><p>Hover or tap a marked line to see how it works.</p></div>
              <button type="button" aria-label="Previous explanation">←</button>
              <button type="button" aria-label="Next explanation">→</button>
            </div>
          </div>
        </div>
      </div>
      <p class="source-hint">Hover or tap a marked line for an explanation. Follow underlined names to their definitions.</p>
    </div>
  </section>
