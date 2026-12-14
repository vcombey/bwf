import Base
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Static.bend as Static
import bend-web-framework@0.1.1.0/Text.bend as Text

def page() -> Html.Html:
  <html lang="en">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <title>Journal · BWF</title>
      <link rel="icon" href={Static.asset_path("singularity/mark.png")} />
      <link rel="stylesheet" href={Static.asset_path("singularity/explorer.css")} />
      {@Html.script_module(Static.asset_path("singularity/explorer.mjs"))}
    </head>
    <body>
      <aside id="files" aria-label="Journal files">
        <input type="search" placeholder="Find files or code" aria-label="Find files or code" />
        <div class="source-tree"></div>
        <a class="archive" download="journal.tar.gz" href={Static.asset_path("singularity/journal.tar.gz")}>journal.tar.gz</a>
      </aside>
      <main>
        <button type="button" aria-controls="files" class="source-toggle">Files</button>
        <pre tabindex="0" aria-label="Journal source code"><code></code></pre>
      </main>
    </body>
  </html>
