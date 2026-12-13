import Base
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Static.bend as Static
import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Htmx.bend as Htmx
import ./Guide.openapi.yaml as Api
import ./Explorer.bend as Explorer
import ./HtmxDemo.bend as HtmxDemo
import ./JournalProof.bend as JournalProof
import ./OpenApiDemo.bend as OpenApiDemo
import ./TranslationDemo.bend as TranslationDemo

def brand() -> Html.Html:
  <a class="brand" href={url("/")} aria-label="BWF home">
    <span class="brand-orbit" aria-hidden="true"></span>BWF
  </a>

def hero() -> Html.Html:
  <section class="hero" aria-labelledby="hero-title">
    <div class="singularity" aria-hidden="true">
      <div class="scene">
        <img class="scene-poster" src={Static.asset_path("singularity/horizon.webp")} alt="" fetchpriority="high" />
        <canvas class="scene-canvas"></canvas>
      </div>
    </div>
    <div class="wrap hero-inner">
      <div class="hero-copy">
        <p class="framework-name">Bend Web Framework</p>
        <h1 id="hero-title">The Singularity<br /><em>Framework.</em></h1>
        <div class="hero-summary" id="bend">
          <p><a href="https://github.com/bendlang/bend#readme">Bend</a> is a programming language designed for AI agents. It brings dependent types to traditional software development. The same idea underlies Lean, which checked AI-assisted proofs of the Riemann hypothesis and the Navier–Stokes blowup result. In Bend, your agent can prove that its code obeys the laws you define, and the compiler checks the proof.</p>
          <p><strong>Bend Web Framework brings this to the web.</strong></p>
        </div>
        <div class="actions">
          <a class="button button-primary" href={Api.url_chapter(Api.ChapterSlugSegment{"installation", Unit{}})}>Get started</a>
          <a class="button button-secondary" href="#framework">Explore BWF</a>
        </div>
      </div>
    </div>
  </section>

def article_alias(+path: String) -> Html.Html:
  <span class="contract-token" data-type="response" data-link={path}>{"\"" ++ path ++ "\""}</span>

def projection_field(+path: String, kind: String) -> Html.Html:
  <div class="projection-field"><dt data-link-source={path}>{path}</dt><dd>{kind}</dd></div>

def article_query() -> Html.Html:
  <pre tabindex="0" aria-label="Article query and surrounding Bend function"><code><span class="code-key">def</span> <span class="code-fn">load_article</span>(
  database: <span class="code-type">String</span>,
  +viewer: <span class="code-type">{"Maybe<&2, Sql.Id<"}</span><span class="code-string">"users"</span><span class="code-type">>></span>,
  +address: <span class="contract-token contract-input" data-type="request" data-link="address">String</span>
) -> <span class="code-type">{"IO(Sql.Outcome(Maybe<&2, Api.ArticleView>))"}</span>:
  <span class="code-key">do</span> <span class="code-type">{"IO<Sql.Outcome(Maybe<&2, Api.ArticleView>)>"}</span>:
    article &lt;- <span class="code-key">sql</span>(database) <span class="code-key">as</span> <span class="code-type">Api.ArticleView</span> <span class="code-string">"""</span>{"\n      "}<span class="code-key">SELECT</span>
        a.slug <span class="code-key">AS</span> {article_alias("article.slug")},
        a.title <span class="code-key">AS</span> {article_alias("article.title")},
        a.description <span class="code-key">AS</span> {article_alias("article.description")},
        a.body <span class="code-key">AS</span> {article_alias("article.body")},
        u.username <span class="code-key">AS</span> {article_alias("article.author.username")},
        <span class="code-key">EXISTS</span> (
          <span class="code-key">SELECT FROM</span> follows f
          <span class="code-key">WHERE</span> f.followed = a.author_id <span class="code-key">AND</span> f.follower = <span class="code-param">{"${viewer}"}</span>
        ) <span class="code-key">AS</span> {article_alias("article.author.following")},
        <span class="code-fn">COALESCE</span>(<span class="code-fn">array_remove</span>(a.tags, <span class="code-literal">NULL</span>::<span class="code-type">text</span>), <span class="code-string">{"'{}'"}</span>::<span class="code-type">text[]</span>)
          <span class="code-key">AS</span> <span class="code-string">"article.tagList"</span>,
        <span class="code-fn">COALESCE</span>((<span class="code-key">SELECT</span> <span class="code-fn">count</span>(*) <span class="code-key">FROM</span> article_favorites f
          <span class="code-key">WHERE</span> f.article_id = a.id), <span class="code-literal">0</span>) <span class="code-key">AS</span> <span class="code-string">"article.favoritesCount"</span>,
        <span class="code-key">EXISTS</span> (<span class="code-key">SELECT FROM</span> article_favorites f
          <span class="code-key">WHERE</span> f.article_id = a.id <span class="code-key">AND</span> f.user_id = <span class="code-param">{"${viewer}"}</span>)
          <span class="code-key">AS</span> <span class="code-string">"article.favorited"</span>,
        <span class="code-fn">COALESCE</span>(<span class="code-fn">to_char</span>(a.created_at, <span class="code-string">'Mon DD, YYYY'</span>), <span class="code-string">''</span>) <span class="code-key">AS</span> published,
        <span class="code-fn">COALESCE</span>(a.author_id = <span class="code-param">{"${viewer}"}</span>, <span class="code-literal">false</span>) <span class="code-key">AS</span> owner
      <span class="code-key">FROM</span> articles a <span class="code-key">JOIN</span> users u <span class="code-key">ON</span> u.id = a.author_id
      <span class="code-key">WHERE</span> a.slug = <span class="contract-token" data-type="request" data-link-source="address">{"${address}"}</span> <span class="code-key">OR</span> a.legacy_id = <span class="code-param">{"${address}"}</span>{"\n         "}<span class="code-key">OR</span> a.id = <span class="code-key">CASE</span>{"\n           "}<span class="code-key">WHEN</span> <span class="code-param">{"${address}"}</span>::<span class="code-type">text</span> ~ <span class="code-string">{"'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'"}</span>{"\n           "}<span class="code-key">THEN</span> <span class="code-param">{"${address}"}</span>::<span class="code-type">text</span>::<span class="code-type">uuid</span> <span class="code-key">END</span>{"\n      "}<span class="code-key">ORDER BY</span> (a.slug = <span class="code-param">{"${address}"}</span>) <span class="code-key">DESC LIMIT</span> <span class="code-literal">1</span>{"\n    "}<span class="code-string">"""</span>{"\n    "}<span class="code-key">return</span> article</code></pre>

def query_demo() -> Html.Html:
  <div class="example contract-demo sql-demo" data-feature-animation data-animation-duration="4600" data-mismatch-type="U32">
    <div class="contract-heading">
      <p class="file-name">routes/article/_slug/get.bend</p>
      <span class="contract-status">Type check succeeded</span>
    </div>
    <div class="sql-projection-layout">
      <div class="contract-source">{article_query()}</div>
      <aside class="projection-record" aria-label="Selected fields of the Bend result type">
        <p class="file-name">openapi.yaml</p>
        <p class="projection-type"><code>Api.ArticleView</code></p>
        <dl>
          {projection_field("article.slug", "String")}
          {projection_field("article.title", "String")}
          {projection_field("article.description", "String")}
          {projection_field("article.body", "String")}
          {projection_field("article.author.username", "String")}
          {projection_field("article.author.following", "Bool")}
        </dl>
        <div class="projection-notes">
          <p class="projection-note projection-correct"><code>u.username</code> supplies a String. <code>EXISTS</code> supplies a Bool. Swapping their aliases fails the build.</p>
          <p class="projection-note projection-error">Aliases swapped. <code>username</code> received a Bool. <code>following</code> received a String.</p>
        </div>
      </aside>
    </div>
  </div>

def query_section() -> Html.Html:
  <section class="selling-point point-sql" id="typedsql" aria-labelledby="sql-title">
    <div class="wrap sql-layout">
      <div class="sql-intro">
        <div class="point-copy">
          <p class="point-name">TypedSQL</p>
          <h2 id="sql-title">Catch SQL errors at build time.</h2>
        </div>
        <div class="point-copy">
          <p>Write arbitrary SQL queries directly in Bend. At build time, PostgreSQL checks the query against your migrated schema, and BWF checks its parameters and result columns against your Bend types.</p>
          <a class="point-link" href={Api.url_chapter(Api.ChapterSlugSegment{"sql-type", Unit{}})}>Read the TypedSQL guide</a>
        </div>
      </div>
      {query_demo()}
    </div>
  </section>

def route_section() -> Html.Html:
  <section class="selling-point point-openapi" id="openapi" aria-labelledby="route-title">
    <div class="wrap openapi-layout">
      <div class="openapi-intro">
        <div class="point-copy">
          <p class="point-name">OpenAPI</p>
          <h2 id="route-title">One contract to rule them all.</h2>
        </div>
        <div class="point-copy">
          <p>BWF generates routes and Bend types from <code>openapi.yaml</code>. Each <code>NewPassword</code> carries a proof that its value satisfies both length limits. BWF also checks forms and controller responses against the contract at build time. Mark an operation with <code>x-bwf-mcp: true</code> to generate an MCP tool that calls the same controller.</p>
          <a class="point-link" href={Api.url_chapter(Api.ChapterSlugSegment{"routage", Unit{}})}>Read the OpenAPI guide</a>
        </div>
      </div>
      {OpenApiDemo.demo()}
    </div>
  </section>

def refresh_section() -> Html.Html:
  <section class="selling-point point-live" id="auto-refresh" aria-labelledby="refresh-title">
    <div class="wrap point-layout">
      <div class="point-copy">
        <p class="point-name">Auto Refresh</p>
        <h2 id="refresh-title">Make your site collaborative in real time.</h2>
        <p>PostgreSQL is your reactive state. When one request commits a change, BWF refreshes every open view watching that data, across users and tabs. Your frontend renders fresh HTML while BWF handles synchronization.</p>
        <a class="point-link" href={Api.url_chapter(Api.ChapterSlugSegment{"auto-refresh", Unit{}})}>Read the Auto Refresh guide</a>
      </div>
      <div class="example refresh-demo" data-feature-animation data-animation-duration="4200">
        <dl class="refresh-rule">
          <dt>When</dt>
          <dd>A comment is saved on this article</dd>
          <dt>Refresh</dt>
          <dd>This article in every reader’s open tab</dd>
        </dl>
        <figure class="collab-demo" data-animation-trigger aria-label="Illustration of two Journal tabs syncing a comment">
          <div class="collab-windows">
            <div class="collab-window collab-author">
              <p class="collab-tab">Camille’s tab</p>
              <div class="collab-body">
                <p class="collab-title">Observatory notes</p>
                <p class="collab-message"><strong>Camille</strong><span>The photos are in.</span></p>
                <div class="collab-compose">
                  <span class="collab-draft-sent" aria-hidden="true">The photos are in.</span>
                  <span class="collab-placeholder">Write a comment…</span>
                </div>
                <div class="collab-actions">
                  <span class="collab-post-target"><span class="collab-post">Post</span><span class="collab-cursor" aria-hidden="true"><span>Camille</span></span></span>
                </div>
              </div>
            </div>
            <div class="collab-window collab-reader">
              <p class="collab-tab">Alex’s tab</p>
              <div class="collab-body">
                <p class="collab-title">Observatory notes</p>
                <p class="collab-message"><strong>Camille</strong><span>The photos are in.</span></p>
                <div class="collab-compose" aria-label="Alex’s draft">I’ll add the{" "}<span class="collab-word"><span class="collab-typed"><span class="collab-letters">captions.</span><span class="collab-cursor" aria-hidden="true"><span>Alex</span></span></span></span></div>
                <span class="collab-draft-label">Draft preserved</span>
              </div>
            </div>
          </div>
          <figcaption class="collab-status">
            <span>WebSocket</span>
            <span class="collab-wire" aria-hidden="true"></span>
            <strong>Comment synced</strong>
          </figcaption>
        </figure>
      </div>
    </div>
  </section>

def htmx_section(demo: Html.Html) -> Html.Html:
  <section class="selling-point point-htmx" id="htmx" aria-labelledby="htmx-title">
    <div class="wrap point-layout">
      <div class="point-copy">
        <p class="point-name">HTMX</p>
        <h2 id="htmx-title">Forms and links are all you need.</h2>
        <p>A few HTML attributes tell HTMX when to search, when to load more, and where to put the results.</p>
        <p>Compare the same search in HTMX, React, and React with TanStack Query.</p>
        <a class="point-link" href={Api.url_chapter(Api.ChapterSlugSegment{"htmx", Unit{}})}>Read the HTMX guide</a>
      </div>
      <div class="htmx-showcase">
        {demo}
        {HtmxDemo.comparison()}
      </div>
    </div>
  </section>

def framework(demo: Html.Html) -> Html.Html:
  <div id="framework">
    {route_section()}
    {JournalProof.section()}
    {query_section()}
    {htmx_section(demo)}
    {refresh_section()}
    {TranslationDemo.section()}
  </div>

def journal() -> Html.Html:
  <section class="journal" id="journal" aria-labelledby="journal-title">
    <div class="wrap journal-inner">
      <div>
        <h2 id="journal-title">Explore the Journal.</h2>
        <p>Journal is BWF’s implementation of the <a href="https://github.com/realworld-apps/realworld">RealWorld example app</a>. Create an account, publish an article, and trace live comments from the OpenAPI route through PostgreSQL to the HTML view.</p>
        <a class="button button-primary" href={Api.url_chapter(Api.ChapterSlugSegment{"journal", Unit{}})}>Start the tutorial</a>
      </div>
      <div class="journal-comparison">
        <table>
          <caption>Selected RealWorld apps</caption>
          <thead><tr><th scope="col">Implementation</th><th scope="col">Client + server lines</th></tr></thead>
          <tbody>
            <tr><th scope="row"><a href="https://github.com/vcombey/bwf/tree/6cc4f53c476400bf612a8912e4ba804af18b14ec/examples/canonical">Journal · 6cc4f53</a></th><td>2,317</td></tr>
            <tr><th scope="row">Next.js + tRPC</th><td>2,824</td></tr>
            <tr><th scope="row">Vue + FastAPI</th><td>4,021</td></tr>
            <tr><th scope="row">React + Django Ninja</th><td>4,139</td></tr>
            <tr><th scope="row">React + Express</th><td>4,191</td></tr>
            <tr><th scope="row">Angular + Spring Boot</th><td>4,449</td></tr>
            <tr><th scope="row">React + ASP.NET Core</th><td>6,300</td></tr>
          </tbody>
        </table>
      </div>
    </div>
  </section>

def document(demo: Html.Html) -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <meta name="description" content="BWF is the Bend Web Framework. Build full-stack web apps with server-rendered HTML, PostgreSQL-checked SQL and typed OpenAPI routes." />
      <meta name="theme-color" content="#090809" />
      <title>BWF — The Singularity Framework</title>
      <link rel="icon" href={Static.asset_path("singularity/mark.png")} />
      <link rel="preload" as="style" href={Static.asset_path("guide.css")} />
      <link rel="stylesheet" href={Static.asset_path("singularity/landing.css")} />
      {@Htmx.assets()}
      {@Html.script_module(Static.asset_path("guide.mjs"))}
    </head>
    <body hx-history="false">
      <a class="skip-link" href="#main">Skip to content</a>
      <header class="site-header">
        <div class="wrap site-nav">
          {brand()}
          <nav aria-label="Main navigation">
            <a href="#code">Code</a>
            <a href="#framework">Framework</a>
            <a href="#journal">Journal</a>
            <a href={url("/guide")}>Docs</a>
            <a href="https://github.com/vcombey/bwf">GitHub</a>
          </nav>
        </div>
      </header>
      <main id="main">
        {hero()}
        {Explorer.section()}
        {framework(demo)}
        {journal()}
      </main>
      <footer class="site-footer">
        <div class="wrap footer-inner">
          {brand()}
          <p>Built with Bend and BWF.</p>
          <a href={url("/guide")}>Documentation</a>
        </div>
      </footer>
    </body>
  </html>

def page(results: HtmxDemo.Results) -> Html.Html:
  document(HtmxDemo.demo(results))

def static_page() -> Html.Html:
  document(HtmxDemo.static_demo())
