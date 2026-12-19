import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Guide.openapi.yaml as Api
import ../Book.bend as Book

def journal() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"journal", Unit{}}, "Your First Project",
    "Build and explore the Journal RealWorld app: accounts, Markdown articles, tags, comments, live Auto Refresh, JSON content negotiation, and MCP tools.", [
    Book.Section{"setup", "1. Starting the Project", Html.Trusted{
      "<p>The BWF repository ships with <strong>Journal</strong>, a full RealWorld-style publishing application under <code>examples/canonical/</code>. Install the <a href=\"/chapitres/installation#prerequisites\">BWF prerequisites</a> including the CLI, npm, libpq, OpenSSL 3 and PostgreSQL server tools, then clone and start the dev server:</p>\n" ++
      "<pre><code data-language=\"shell\">git clone https://github.com/vcombey/bwf.git &amp;&amp;\n" ++
      "cd bwf/examples/canonical &amp;&amp;\n" ++
      "npm ci &amp;&amp;\n" ++
      "bwf dev</code></pre>\n" ++
      "<p>On first launch, <code>bwf dev</code> initializes a local PostgreSQL cluster in <code>.bwf/postgres</code>, runs migrations, builds CSS and JS assets, and prints the local URL.</p>\n" ++
      "<ul>\n" ++
      "<li>If PostgreSQL server binaries are not on <code>PATH</code>, point <code>BWF_PG_BIN</code> at the directory containing <code>postgres</code>, <code>initdb</code>, and <code>pg_ctl</code> (for example <code>export BWF_PG_BIN=\"$(brew --prefix postgresql@18)/bin\"</code>).</li>\n" ++
      "<li>If port <code>18088</code> is busy, substitute the port printed by BWF in the examples below.</li>\n" ++
      "</ul>\n" ++
      "<h3>Project layout</h3>\n" ++
      "<p>All paths in the rest of this tutorial live under <code>examples/canonical/</code>:</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Path</th><th scope=\"col\">Role</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Migrations/000_journal_schema.sql</code></td><td>PostgreSQL tables, constraints, indexes, and SQL helper functions</td></tr>\n" ++
      "<tr><td><code>openapi.yaml</code></td><td>HTTP routes, access levels, request/response schemas, and MCP flags</td></tr>\n" ++
      "<tr><td><code>main.bend</code></td><td>Calls <code>GenRoutes.dispatch_localized</code></td></tr>\n" ++
      "<tr><td><code>routes/layout.bend</code></td><td>Shared document, translated navigation and browser assets</td></tr>\n" ++
      "<tr><td><code>routes/not_found.bend</code>, <code>routes/error.bend</code></td><td>404 inside the Journal layout and standalone 500</td></tr>\n" ++
      "<tr><td><code>routes/</code></td><td>One <code>.bend</code> file per HTTP verb (<code>get.bend</code>, <code>post.bend</code>, <code>delete.bend</code>, …) with Typed SQL and inline HTML</td></tr>\n" ++
      "<tr><td><code>components/</code></td><td>The home and profile pages both use <code>components/Feed.bend</code> to render article cards and pagination.</td></tr>\n" ++
      "<tr><td><code>Model/</code></td><td>Shared domain helpers (<code>Draft.title</code>, validation, follow relationships)</td></tr>\n" ++
      "<tr><td><code>static/</code></td><td>Tailwind stylesheet, UI components, and client Markdown renderer (<code>journal.mjs</code>)</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Open the displayed URL. <code>Fixtures.sql</code> provides five writers and twenty articles. Sign in locally as <code>camille@example.test</code> with <code>journal-demo</code> to edit a post. See <a href=\"/chapitres/migrations#fixtures\">Development fixtures</a> to reset the feed.</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/feed.png\" alt=\"Journal home feed showing published articles, favorite counters, Global and Following toggles, and Popular tags sidebar\" loading=\"lazy\" />\n" ++
      "  <figcaption>The Journal home feed at <code>/</code> after publishing three articles with tags and favorites.</figcaption>\n" ++
      "</figure>"}},

    Book.Section{"schema", "2. Designing the Database Schema", Html.Trusted{
      "<p>BWF treats PostgreSQL migrations as the single source of truth for your data model. At compile time, BWF boots a scratch PostgreSQL instance, applies every file in <code>Migrations/</code>, verifies every <code>sql</code> block against the live catalog, and generates typed records in <code>Gen/Types.bend</code>.</p>\n" ++
      "<h3>Core tables and constraints</h3>\n" ++
      "<p>In <code>Migrations/000_journal_schema.sql</code>, integrity rules—uniqueness, foreign keys, length checks, and self-follow guards—live directly in SQL:</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE users (\n" ++
      "  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),\n" ++
      "  email text NOT NULL UNIQUE,\n" ++
      "  password_hash text NOT NULL,\n" ++
      "  username text NOT NULL UNIQUE DEFAULT 'user_' || replace(gen_random_uuid()::text, '-', ''),\n" ++
      "  bio text,\n" ++
      "  image text\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE articles (\n" ++
      "  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),\n" ++
      "  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  title text NOT NULL CHECK (length(trim(title)) &gt; 0 AND length(title) &lt;= 200),\n" ++
      "  body text NOT NULL CHECK (length(body) &lt;= 20000),\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now(),\n" ++
      "  slug text NOT NULL UNIQUE DEFAULT gen_random_uuid()::text,\n" ++
      "  description text NOT NULL DEFAULT '',\n" ++
      "  tags text[] NOT NULL DEFAULT '{}',\n" ++
      "  updated_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");\n" ++
      "CREATE INDEX articles_timeline ON articles (created_at DESC, id DESC);\n" ++
      "CREATE INDEX articles_tags ON articles USING gin (tags);\n" ++
      "\n" ++
      "CREATE TABLE follows (\n" ++
      "  follower uuid REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  followed uuid REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (follower, followed),\n" ++
      "  CHECK (follower &lt;&gt; followed)\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE article_favorites (\n" ++
      "  user_id uuid REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  article_id uuid REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (user_id, article_id)\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE article_comments (\n" ++
      "  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,\n" ++
      "  article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 20000),\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");</code></pre>\n" ++
      "<h3>SQL helper functions</h3>\n" ++
      "<p>The same migration defines two PostgreSQL functions used by article writes so slug generation and tag normalization stay atomic inside the database:</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE FUNCTION journal_slug(title text) RETURNS text\n" ++
      "LANGUAGE sql VOLATILE AS $$\n" ++
      "  SELECT coalesce(nullif(trim(both '-' FROM left(regexp_replace(lower(title), '[^a-z0-9]+', '-', 'g'), 80)), ''),\n" ++
      "    'article') || '-' || gen_random_uuid()::text\n" ++
      "$$;\n" ++
      "\n" ++
      "CREATE FUNCTION journal_tags(tags text) RETURNS text[]\n" ++
      "LANGUAGE sql IMMUTABLE AS $$\n" ++
      "  SELECT ARRAY(SELECT DISTINCT btrim(tag) FROM unnest(string_to_array(tags, ',')) tag\n" ++
      "    WHERE btrim(tag) &lt;&gt; '' ORDER BY btrim(tag))\n" ++
      "$$;</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Composite primary keys on <code>follows</code> and <code>article_favorites</code> guarantee idempotent toggles without duplicate rows.</li>\n" ++
      "<li>Typed SQL infers exact column types—including <code>Gen.UserId</code>, <code>Gen.ArticleId</code>, and <code>text[]</code>—directly from these DDL statements. See <a href=\"/chapitres/migrations\">Database &amp; Migrations</a> and <a href=\"/chapitres/relations-sql\">Relationships</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"routing", "3. Defining the OpenAPI Contract &amp; Routes", Html.Trusted{
      "<p>Every route in the Journal is declared in <code>openapi.yaml</code>. During <code>bwf check</code>, BWF writes the router to <code>Gen/Routes.bend</code> and the decoders, URL builders and response types to <code>Gen/Types.bend</code>. In <code>main.bend</code>, use a relative Bend import like <code>import ./Gen/Types.bend as Gen</code>.</p>\n" ++
      "<h3>Declaring operations in <code>openapi.yaml</code></h3>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /:\n" ++
      "    get:\n" ++
      "      operationId: home\n" ++
      "      x-bwf-htmx: true\n" ++
      "      x-bwf-access: visitor\n" ++
      "      x-bwf-response-type: Feed\n" ++
      "      parameters:\n" ++
      "        - {$ref: '#/components/parameters/tag'}\n" ++
      "        - {$ref: '#/components/parameters/feed'}\n" ++
      "        - {$ref: '#/components/parameters/page'}\n" ++
      "      responses:\n" ++
      "        '200': {$ref: '#/components/responses/Page'}\n" ++
      "        '400': {$ref: '#/components/responses/400'}\n" ++
      "        '500': {$ref: '#/components/responses/500'}\n" ++
      "\n" ++
      "  /article/{slug}:\n" ++
      "    parameters:\n" ++
      "      - {$ref: '#/components/parameters/slug'}\n" ++
      "    get:\n" ++
      "      operationId: article\n" ++
      "      x-bwf-mcp: true\n" ++
      "      x-bwf-access: session\n" ++
      "      x-bwf-response-type: ArticlePage\n" ++
      "      responses:\n" ++
      "        '200':\n" ++
      "          content:\n" ++
      "            text/html: {schema: {type: string}}\n" ++
      "            application/json: {schema: {$ref: '#/components/schemas/ArticleDetails'}}\n" ++
      "        '404': {$ref: '#/components/responses/404'}\n" ++
      "        '406': {description: Neither article representation is acceptable.}\n" ++
      "        '500': {$ref: '#/components/responses/500'}\n" ++
      "\n" ++
      "  /articles:\n" ++
      "    post:\n" ++
      "      operationId: createArticle\n" ++
      "      x-bwf-access: signed-in\n" ++
      "      x-bwf-mcp: true\n" ++
      "      x-bwf-response-type: ArticlePublication\n" ++
      "      requestBody: {$ref: '#/components/requestBodies/ArticleForm'}\n" ++
      "      responses:\n" ++
      "        '201':\n" ++
      "          content:\n" ++
      "            application/json: {schema: {$ref: '#/components/schemas/PublishedArticle'}}\n" ++
      "            text/html: {schema: {type: string}}\n" ++
      "        '303': {$ref: '#/components/responses/Redirect'}\n" ++
      "        '422': {$ref: '#/components/responses/422'}</code></pre>\n" ++
      "<h3>Filesystem routes and entry point (<code>routes/</code> + <code>main.bend</code>)</h3>\n" ++
      "<p>Each path and HTTP verb in <code>openapi.yaml</code> maps deterministically to one file under <code>routes/</code> exporting <code>action</code> and optionally <code>validate</code> for forms, using <code>_param</code> for path captures:</p>\n" ++
      "<pre><code data-language=\"text\">GET    /                                    → routes/get.bend\n" ++
      "GET    /article/{slug}                      → routes/article/_slug/get.bend\n" ++
      "DELETE /article/{slug}                      → routes/article/_slug/delete.bend\n" ++
      "POST   /articles                            → routes/articles/post.bend\n" ++
      "GET    /article/{slug}/comments             → routes/article/_slug/comments/get.bend\n" ++
      "POST   /article/{slug}/comments             → routes/article/_slug/comments/post.bend\n" ++
      "DELETE /article/{slug}/comments/{comment}   → routes/article/_slug/comments/_comment/delete.bend</code></pre>\n" ++
      "<p>After adding operations to <code>openapi.yaml</code>, run <code>bwf sync</code> in <code>examples/canonical/</code>. BWF creates missing actions and checks their signatures at build time. Journal renders each field error in a <code>&lt;ui-field-error&gt;</code> element. In <code>main.bend</code>, <code>Form.inline_error</code> leaves the message as plain text.</p>\n" ++
      "<pre><code data-language=\"bend\">import ./Gen/Routes.bend as GenRoutes\n" ++
      "import bend-web-framework@0.1.2.0/Form.bend as Form\n" ++
      "\n" ++
      "def app(config: Controller.Config, request: Http.Request) -&gt; IO(Http.Response):\n" ++
      "  GenRoutes.dispatch_localized(~Form.inline_error, config, request)</code></pre>\n" ++
      "<p><code>dispatch_localized</code> reads <code>Accept-Language</code> and adds <code>Vary: Accept-Language</code> to HTML responses. In <code>routes/layout.bend</code>, change the navigation label and reload two pages. Both use the same <code>layout</code> function. Open <code>/unknown/path</code> to see <code>not_found()</code> inside that navigation.</p>\n" ++
      "<p>Because <code>GET /docs</code> serves the exact OpenAPI document compiled into the router, interactive documentation at <code>http://127.0.0.1:18088/docs</code> can never drift from the implementation:</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/swagger.png\" alt=\"Swagger UI at /docs listing the Bwf Journal OpenAPI 3.2 endpoints\" loading=\"lazy\" />\n" ++
      "  <figcaption>Interactive Swagger UI served from <code>/docs</code>, generated directly from <code>examples/canonical/openapi.yaml</code>.</figcaption>\n" ++
      "</figure>\n" ++
      "<p>See <a href=\"/chapitres/routage\">Routing</a> and <a href=\"/chapitres/controleurs\">Controller &amp; Actions</a> for the full list of <code>x-bwf-*</code> extensions.</p>"}},

    Book.Section{"feed", "4. Building the Article Feed", Html.Trusted{
      "<p>The feed at <code>GET /</code> shows ten articles per page. The query fetches an eleventh row to decide whether to show a next link. It reads one <code>Gen.ArticleSummary</code> per card and leaves the Markdown body in the database.</p>\n" ++
      "<h3>Typed SQL projection in <code>routes/get.bend</code></h3>\n" ++
      "<p>Use the raw string <code>tag</code> for the empty filter. The array comparison needs a typed element from <code>articles.tags</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}</code></pre>\n" ++
      "<pre><code data-language=\"typedsql\">rows &lt;- sql as Gen.ArticleSummary \"\"\"\n" ++
      "  SELECT a.slug, a.title, a.description, u.username,\n" ++
      "    COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS tags,\n" ++
      "    COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS \"favoritesCount\",\n" ++
      "    EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,\n" ++
      "    COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published\n" ++
      "  FROM articles a JOIN users u ON u.id = a.author_id\n" ++
      "  WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${filter_tag}::text])\n" ++
      "    AND (NOT ${following}::boolean OR EXISTS (\n" ++
      "      SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))\n" ++
      "  ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint\n" ++
      "\"\"\"</code></pre>\n" ++
      "<ul>\n" ++
      "<li>TypedSQL checks the columns at compile time. When it reads a row, the decoder builds <code>Gen.ArticleSlug</code> and <code>Gen.Username</code> with their proofs. An invalid value in the database fails the read before rendering.</li>\n" ++
      "<li>When <code>${viewer}</code> is <code>None{}</code> (signed-out visitor), PostgreSQL receives <code>NULL</code> and both <code>EXISTS</code> expressions cleanly evaluate to <code>false</code>.</li>\n" ++
      "<li>For htmx pagination clicks (<code>fragment = True{}</code>), the action returns <code>Gen.Feed200Fragment{Feed.list(...)}</code> and skips the popular-tags query.</li>\n" ++
      "</ul>\n" ++
      "<h3>Rendering cards and checked URLs in <code>components/Feed.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def card(article: Gen.ArticleSummary, signed_in: Bool) -&gt; Html.Html:\n" ++
      "  Gen.ArticleSummary{+slug, Gen.ArticleTitle{title, _}, Gen.ArticleDescription{description, _}, username, tags, favorites_count, favorited, published} = article\n" ++
      "  &lt;article class=\"grid gap-2 py-4 wrap-anywhere\"&gt;\n" ++
      "    &lt;header class=\"flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)\"&gt;\n" ++
      "      &lt;div&gt;{author(username)}&lt;small class=\"ms-2\"&gt;{published}&lt;/small&gt;&lt;/div&gt;\n" ++
      "      {favorite_control(slug, Gen.encode_ArticleFavoritesCount(favorites_count), favorited, signed_in)}\n" ++
      "    &lt;/header&gt;\n" ++
      "    &lt;section&gt;\n" ++
      "      &lt;h2 class=\"text-lg font-semibold\"&gt;&lt;a href={url(\"/article/{slug}\")}&gt;{title}&lt;/a&gt;&lt;/h2&gt;\n" ++
      "      &lt;p&gt;{description}&lt;/p&gt;\n" ++
      "    &lt;/section&gt;\n" ++
      "    &lt;footer class=\"flex flex-wrap gap-2 empty:hidden\"&gt;{tag_links(tags)}&lt;/footer&gt;\n" ++
      "  &lt;/article&gt;\n" ++
      "\n" ++
      "def list(source: Source, +rows: List&lt;&amp;2, Gen.ArticleSummary&gt;, signed_in: Bool, page: U32) -&gt; Html.Html:\n" ++
      "  +more = Nat.is_gt(List.length(&amp;2, Gen.ArticleSummary, rows), 10n)\n" ++
      "  &lt;div id=\"article-feed\"&gt;{entries(rows, signed_in)}{pagination(source, page, more)}&lt;/div&gt;</code></pre>\n" ++
      "<p><code>url(\"/article/{slug}\")</code> is checked at compile time against <code>openapi.yaml</code>: renaming the path or passing the wrong parameter type is a compiler error. See <a href=\"/chapitres/sql-type\">Typed SQL</a>, <a href=\"/chapitres/vues-html\">Views &amp; HTML</a>, and <a href=\"/chapitres/pagination\">Pagination</a>.</p>"}},

    Book.Section{"accounts", "5. Accounts &amp; Inline Form Validation", Html.Trusted{
      "<p>To test the app interactively, register two accounts in separate browser windows (or a normal window and a private window): <code>camille</code> (<code>camille@example.test</code>) and <code>lou</code> (<code>lou@example.test</code>), each with a password of at least 8 characters. Every <code>POST</code> form automatically includes a session-bound CSRF token injected by BWF.</p>\n" ++
      "<p>After creating <code>camille</code>, type that name in a private window. Wait 400 ms. Only the username is checked. Change it to <code>lou</code> to see the availability message.</p>\n" ++
      "<figure class=\"guide-shot\"><img src=\"/static/guide-journal/register-preview.png\" alt=\"Journal shows Username already taken under camille while email and password are empty\" loading=\"lazy\" /><figcaption>The 200 HTML fragment updates the username message before submission.</figcaption></figure>\n" ++
      "<h3>Validating, hashing, and signing in (<code>routes/register/post.bend</code>)</h3>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))\n\ndef action(context: Controller.Context, account: Gen.Registration) -&gt; IO(Gen.RegisterResult(Account.BusinessError)):\n  Gen.Registration{name,email,password} = account\n  do IO&lt;Gen.RegisterResult(Account.BusinessError)&gt;:\n    hash : Result&lt;&amp;1,&amp;1,U32 &amp; String,String&gt; &lt;- Auth.hash(Gen.encode_NewPassword(password))\n    store_account(hash, context, name, email)</code></pre>\n" ++

      "<p>Type a username. The browser sends <code>BWF-Validate: username</code> to <code>POST /register</code>. The view returns the form and <code>hx-select</code> extracts the message. BWF runs <code>validate</code> again before <code>action</code> on submission.</p>\n" ++
      "<pre><code data-language=\"bend\">def username_feedback(locale: GenMessages.Locale, status: Form.Status&lt;Gen.AccountUsernameError, Account.UsernameError&gt;) -&gt; Html.Html:\n  match status:\n    case Form.Unseen{}: &lt;&gt;&lt;/&gt;\n    case Form.Passed{}: &lt;span class=\"text-sm text-muted-foreground\"&gt;{GenMessages.username_available(locale)}&lt;/span&gt;\n    case Form.Failed{reason}:\n      &lt;ui-field-error id=\"error-username\" data-slot=\"field-error\" data-bwf-error-for=\"username\" match=\"true\" role=\"alert\"&gt;\n        &lt;strong&gt;{GenMessages.translate(locale, username_message(reason))}&lt;/strong&gt;\n      &lt;/ui-field-error&gt;</code></pre>\n" ++

      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/register-error.png\" alt=\"Registration form returning HTTP 422 with inline error message under the Password field\" loading=\"lazy\" />\n" ++
      "<figcaption>With browser checks disabled for this test, a short password reaches the server. The 422 response keeps the name and email. The browser retains the password locally.</figcaption>\n" ++
      "</figure>\n" ++
      "<ul>\n" ++
      "<li><code>Auth.hash(Gen.encode_NewPassword(password))</code> hashes passwords with salted <code>scrypt</code> before insertion.</li>\n" ++
      "<li><code>ON CONFLICT DO NOTHING RETURNING id</code> turns duplicate emails or usernames into <code>Done{None{}}</code> and lets the action return a translated field error with HTTP <code>422</code>.</li>\n" ++
      "<li><code>Contract.SignIn</code> rotates the session cookie in <code>bwf_sessions</code> and redirects with <code>303 See Other</code>. See <a href=\"/chapitres/authentification\">Authentication</a>, <a href=\"/chapitres/validation\">Validation</a>, and <a href=\"/chapitres/sessions\">Session</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"articles", "6. Creating &amp; Editing Articles", Html.Trusted{
      "<p>Both publishing a new article (<code>POST /articles</code>) and editing an existing one (<code>POST /editor/{slug}</code>) declare <code>x-bwf-access: signed-in</code> in <code>openapi.yaml</code>. BWF verifies the session before calling the controller and passes a typed <code>Controller.SignedIn</code> value containing the authenticated user ID.</p>\n" ++
      "<h3>Shared editor form in <code>routes/editor/get.bend</code></h3>\n" ++
      "<p>One HTML form handles both creation and editing by switching its typed <code>action</code> URL on <code>Maybe&lt;&amp;2, Gen.ArticleSlug&gt;</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def page(locale: GenMessages.Locale, article: Maybe&lt;&amp;2, Gen.ArticleSlug&gt;,\n" ++
      "         title: Form.Field&lt;Gen.ArticleFormTitleError, Draft.Blank&gt;,\n" ++
      "         description: Form.Field&lt;Gen.ArticleFormDescriptionError, Draft.Blank&gt;,\n" ++
      "         body: Form.Field&lt;Gen.ArticleFormBodyError, Draft.Blank&gt;, tags: Form.Field&lt;Gen.ArticleFormTagsError, Empty&gt;) -&gt; Html.Html:\n" ++
      "  match article:\n" ++
      "    case None{}:\n" ++
      "      document(\"Write an article\", &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/articles\")}&gt;{fields(locale, title, description, body, tags)}&lt;/form&gt;)\n" ++
      "    case Some{slug}:\n" ++
      "      document(\"Edit article\", &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/editor/{slug}\")}&gt;{fields(locale, title, description, body, tags)}&lt;/form&gt;)</code></pre>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/editor.png\" alt=\"Journal article editor filled with a title, description, Markdown body, and comma-separated tags\" loading=\"lazy\" />\n" ++
      "  <figcaption>The article editor at <code>/editor</code> with a Markdown draft and comma-separated tags ready to publish.</figcaption>\n" ++
      "</figure>\n" ++
      "<h3>Inserting and returning a typed redirect (<code>routes/articles/post.bend</code>)</h3>\n" ++
      "<p>A POST with <code>BWF-Validate: title</code> checks just the title. On publication BWF checks every field and runs the same <code>validate</code>. Journal trims the title and description and preserves Markdown indentation. Only a valid form reaches <code>action</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.SignedIn, input: Gen.CreateArticleInput) -&gt; IO(Gen.CreateArticleValidation(Draft.BusinessError)):\n" ++
      "  Gen.fields_CreateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,\n" ++
      "    Form.keep(~Maybe&lt;&amp;2, Gen.ArticleFormTags&gt;, ~Empty))</code></pre>\n" ++
      "<pre><code data-language=\"typedsql\">def action(context: Controller.SignedIn, format: Accept.Representation, input: Gen.ArticleForm) -&gt; Action.Task&lt;Gen.ArticlePublicationResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  Gen.ArticleForm{+title, description, body, tags} = input\n" ++
      "  do Action.Task:\n" ++
      "    article &lt;- sql as Gen.PublishedArticle \"\"\"\n" ++
      "      INSERT INTO articles (slug, author_id, title, description, body, tags)\n" ++
      "      VALUES\n" ++
      "        (\n" ++
      "          journal_slug(${title}),\n" ++
      "          ${author},\n" ++
      "          ${title},\n" ++
      "          ${description},\n" ++
      "          ${body},\n" ++
      "          journal_tags(COALESCE(${tags}, ''))\n" ++
      "        )\n" ++
      "      RETURNING slug\n" ++
      "    \"\"\"\n" ++
      "    return created(format, article)</code></pre>\n" ++
      "<p>TypedSQL checks <code>RETURNING slug</code> against <code>PublishedArticle</code> and validates the slug as an <code>ArticleSlug</code>. The publication contract declares no 404. If the insert returns no row, the slug is invalid or the query fails, BWF returns 500 before calling <code>created</code>.</p>\n" ++
      "<p>For browsers (<code>Accept.Html{}</code>), <code>created</code> returns <code>Gen.ArticlePublication303{Contract.To{url(\"/article/{slug}\")}}</code>. For JSON clients (<code>Accept.Json{}</code>), the exact same controller returns <code>201 Created</code> with <code>{\"slug\": \"...\"}</code>.</p>\n" ++
      "<h3>Enforcing ownership in SQL (<code>routes/editor/_slug/post.bend</code>)</h3>\n" ++
      "<p>Editing an article never regenerates its slug, and enforces authorship directly in the <code>WHERE</code> clause so no separate read-then-check race is possible:</p>\n" ++
      "<pre><code data-language=\"typedsql\">def action(context: Controller.SignedIn, address: Gen.ArticleSlug, input: Gen.ArticleForm) -&gt; Action.Task&lt;Gen.ArticleEditResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  Gen.ArticleForm{title, description, body, tags} = input\n" ++
      "  +slug = address\n" ++
      "  do Action.Task:\n" ++
      "    _ &lt;- sql \"\"\"\n" ++
      "      UPDATE articles\n" ++
      "      SET\n" ++
      "        title = ${title},\n" ++
      "        description = ${description},\n" ++
      "        body = ${body},\n" ++
      "        tags = journal_tags (COALESCE(${tags}, '')),\n" ++
      "        updated_at = now()\n" ++
      "      WHERE\n" ++
      "        slug = ${slug}\n" ++
      "        AND author_id = ${author}\n" ++
      "      RETURNING\n" ++
      "        slug\n" ++
      "    \"\"\"\n" ++
      "    return redirect(url(\"/article/{slug}\"))</code></pre>\n" ++
      "<p>Journal declares <code>x-bwf-error-page: true</code> on its shared 404 and 500 responses. If the article is missing or belongs to another author, the update returns no rows. The browser gets <code>not_found.bend</code> with the Journal layout. A JSON client gets <code>{\"statusCode\":404,\"message\":\"Not found\"}</code>. A database failure uses <code>error.bend</code> for HTML and a generic message for JSON.</p>\n"}},

    Book.Section{"live", "7. Comments, Markdown &amp; Live Auto Refresh", Html.Trusted{
      "<p>The article page (<code>GET /article/{slug}</code>) combines three BWF features: <code>Action.Task</code> for short-circuiting <code>404</code>/<code>500</code> outcomes, client-side Markdown rendering, and PostgreSQL-backed <strong>Auto Refresh</strong> so comments, edits, and favorite counts stream to open tabs without losing unsent form input.</p>\n" ++
      "<h3>Typed refresh filter in <code>routes/article/_slug/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def should_refresh(address: String, article: Gen.ArticleId,\n" ++
      "                   articles: Gen.change_list(Gen.table.Article{}),\n" ++
      "                   comments: Gen.change_list(Gen.table.ArticleComment{}),\n" ++
      "                   favorites: Gen.change_list(Gen.table.ArticleFavorite{}),\n" ++
      "                   users: Gen.change_list(Gen.table.User{}),\n" ++
      "                   follows: Gen.change_list(Gen.table.Follow{})) -&gt; Bool:\n" ++
      "  match favorites users follows:\n" ++
      "    case Nil{} Nil{} Nil{}:\n" ++
      "      Gen.any_change(~Gen.table.Article{}, ~String, ~(key =&gt; row =&gt; matches_address(key, Gen.Article.slug(row))), address, articles) ||\n" ++
      "        Gen.any_change(~Gen.table.ArticleComment{}, ~Gen.ArticleId, ~comment_matches, article, comments)\n" ++
      "    case _ _ _: True{}\n" ++
      "\n" ++
      "def article_filter(slug: Gen.ArticleSlug, article: Gen.ArticleId) -&gt; Refresh.Filter:\n" ++
      "  Gen.ArticleSlug{address, _} = slug\n" ++
      "  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{},\n" ++
      "    Gen.table.ArticleFavorite{}, Gen.table.User{}, Gen.table.Follow{}],\n" ++
      "    should_refresh(address, article))\n" ++
      "\n" ++
      "def html(viewer: Maybe&lt;&amp;2, Gen.UserId&gt;, +address: Gen.ArticleSlug) -&gt; Action.Task&lt;Gen.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;:\n" ++
      "  -R = Gen.ArticlePageResponse&lt;Accept.Html{}&gt;\n" ++
      "  do Action.Task:\n" ++
      "    id &lt;- sql \"\"\"\n" ++
      "      SELECT id FROM articles WHERE slug = ${address}\n" ++
      "    \"\"\"\n" ++
      "    Action.Task{do IO&lt;Result&lt;&amp;1, &amp;1, R, R&gt;&gt;:\n" ++
      "      reply : R &lt;- Live.autoRefreshWith(R,\n" ++
      "        article_filter(address, id), Gen.ArticlePageUnchanged{}, load_view(viewer, Accept.Html{}, address))\n" ++
      "      return Done{reply}}</code></pre>\n" ++
      "<h3>Load the comment form from the article</h3>\n" ++
      "<p>In <code>routes/article/_slug/get.bend</code>, keep the Markdown body and the comment list. Show this link above the list for signed-in readers. Without JavaScript it opens the form page. With htmx the form replaces the link.</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;div class=\"prose prose-neutral dark:prose-invert whitespace-pre-wrap wrap-anywhere\"\n     hx-disable=\"true\" data-markdown=\"true\"&gt;{body}&lt;/div&gt;\n\n&lt;div id={\"comment-slot-\" ++ Gen.encode_ArticleSlug(slug)} hx-preserve=\"true\"&gt;\n  &lt;a\n    href={url(\"/article/{slug}/comments\")}\n    hx-get={url(\"/article/{slug}/comments\")}\n    hx-trigger=\"load\"\n    hx-select=\"#comment-form\"\n    hx-swap=\"outerHTML ignoreTitle:true\"\n    hx-push-url=\"false\"\n  &gt;Write a comment&lt;/a&gt;\n&lt;/div&gt;</code></pre>\n" ++
      "<p>Add the GET beside the POST in <code>routes/article/_slug/comments/get.bend</code>. Give the form the ID <code>comment-form</code> so that <code>hx-select</code> can extract it. The action receives the field state directly.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(locale: GenMessages.Locale, context: Controller.SignedIn, +slug: Gen.ArticleSlug,\n           form: Gen.CommentView&lt;Draft.CommentBusinessError&gt;) -&gt; IO(Gen.MemberPageResponse):\n  Gen.CommentView{+field} = form\n  Form.Field{_, status} = field\n  +error = comment_error(locale, status)\n  do IO&lt;Gen.MemberPageResponse&gt;:\n    return Gen.MemberPage200{&lt;&gt;\n      &lt;head&gt;&lt;title&gt;Write a comment&lt;/title&gt;&lt;/head&gt;\n      &lt;a href={url(\"/article/{slug}\")}&gt;Back to article&lt;/a&gt;\n      &lt;form\n        id=\"comment-form\"\n        hx-push-url=\"false\"\n        hx-target=\"this\"\n        hx-swap=\"none\"\n        data-bwf-form-error=\"journal-form-error\"\n        data-bwf-clear-on-204=\"body\"\n        method=\"post\"\n        action={url(\"/article/{slug}/comments\")}\n      &gt;\n        &lt;section class=\"grid gap-4\"&gt;\n          &lt;ui-field data-slot=\"field\"&gt;\n            &lt;ui-field-label id=\"article-body-label\" data-slot=\"field-label\"&gt;\n              &lt;label for=\"article-body\"&gt;Write a comment&lt;/label&gt;\n            &lt;/ui-field-label&gt;\n            &lt;ui-textarea&gt;&lt;textarea data-slot=\"textarea\" id=\"article-body\" name=\"body\" rows=\"3\"&gt;{Form.value(~Gen.CommentFormBodyError, ~Draft.Blank, field)}&lt;/textarea&gt;&lt;/ui-textarea&gt;\n            {@Text.choose(Html.Html, Maybe.is_none(&amp;2, String, error), &lt;&gt;&lt;/&gt;,\n              &lt;ui-field-error id=\"error-body\" data-slot=\"field-error\" data-bwf-error-for=\"body\" match=\"true\" role=\"alert\"&gt;\n                {Text.value_or(error, \"\")}\n              &lt;/ui-field-error&gt;)}\n          &lt;/ui-field&gt;\n          &lt;ui-button&gt;\n            &lt;button data-slot=\"button\" data-variant=\"solid\" type=\"submit\" class=\"justify-self-start\"&gt;Post comment&lt;/button&gt;\n          &lt;/ui-button&gt;\n        &lt;/section&gt;\n      &lt;/form&gt;\n    &lt;/&gt;}</code></pre>\n" ++
      "<ul>\n" ++
      "<li><code>static/journal.mjs</code> parses elements marked <code>data-markdown=\"true\"</code> with <code>marked</code> and sanitizes the HTML with <code>DOMPurify</code>, re-running on every <code>bwf:refresh</code> event.</li>\n" ++
      "<li>Adding or removing a favorite, following or unfollowing an author, and posting or deleting a comment all return <code>204 No Content</code> on success, with or without htmx. These actions take no <code>fragment</code> argument. Auto Refresh requires JavaScript to update the page.</li>\n" ++
      "<li>The attribute <code>data-bwf-clear-on-204=\"body\"</code> clears the sender's textarea while PostgreSQL triggers Auto Refresh to morph the updated comment list into every viewer's page.</li>\n" ++
      "<li>On a <code>422</code>, <code>Form.value</code> keeps the submitted text and the form displays the translated error below the comment.</li>\n" ++
      "<li><code>hx-delete={url(\"/article/{slug}/comments/{comment}\")}</code> is checked against <code>DELETE /article/{slug}/comments/{comment}</code> in <code>openapi.yaml</code> (handled by <code>routes/article/_slug/comments/_comment/delete.bend</code>) and automatically sends the session CSRF token.</li>\n" ++
      "</ul>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/article.png\" alt=\"Journal article page showing rendered Markdown, Edit and Delete controls for the author, favorite count, comment form, and comments from Camille and Lou\" loading=\"lazy\" />\n" ++
      "  <figcaption>The article page viewed as Camille: rendered Markdown, author controls, and comments (only Camille's own comment shows <strong>Delete comment</strong>).</figcaption>\n" ++
      "</figure>\n" ++
      "<h3>Try Auto Refresh across two windows</h3>\n" ++
      "<ol>\n" ++
      "<li>Open the same article URL in Camille's window and Lou's private window.</li>\n" ++
      "<li>In Camille's window, start typing a reply in <strong>Write a comment</strong> without submitting it.</li>\n" ++
      "<li>In Lou's window, post a new comment. Lou's comment appears live in Camille's window while Camille's unsent draft stays intact in the textarea.</li>\n" ++
      "</ol>\n" ++
      "<p>See <a href=\"/chapitres/auto-refresh\">Auto Refresh</a> and <a href=\"/chapitres/htmx\">htmx</a> for how DOM morphing and reconnect recovery work.</p>"}},

    Book.Section{"api-mcp", "8. JSON API &amp; MCP", Html.Trusted{
      "<p>Because <code>GET /article/{slug}</code> declares both <code>text/html</code> and <code>application/json</code> in <code>openapi.yaml</code>, the controller branches on <code>Accept.Representation</code> and serves structured JSON from the same URL without duplicating routes or queries.</p>\n" ++
      "<h3>Content negotiation via <code>Accept</code></h3>\n" ++
      "<pre><code data-language=\"shell\">curl -i -H 'Accept: application/json' \\\n" ++
      "  \"http://127.0.0.1:18088/article/&lt;slug&gt;\"</code></pre>\n" ++
      "<pre><code data-language=\"json\">{\n" ++
      "  \"slug\": \"building-the-journal-app-with-bend-and-typed-sql-...\",\n" ++
      "  \"title\": \"Building the Journal app with Bend and Typed SQL\",\n" ++
      "  \"description\": \"Tracing a full request from OpenAPI route contracts through PostgreSQL queries and HTML views.\",\n" ++
      "  \"body\": \"## One contract from HTTP to SQL\\n...\",\n" ++
      "  \"author\": { \"username\": \"camille\", \"following\": false },\n" ++
      "  \"tagList\": [\"architecture\", \"bend\", \"typedsql\"],\n" ++
      "  \"favoritesCount\": 2,\n" ++
      "  \"favorited\": false\n" ++
      "}</code></pre>\n" ++
      "<h3>Exposing operations as MCP tools</h3>\n" ++
      "<p>In <code>openapi.yaml</code>, the Journal marks <code>GET /article/{slug}</code>, <code>QUERY /articles</code> and <code>POST /articles</code> with <code>x-bwf-mcp: true</code>. The generated router exposes those three tools at <code>/mcp</code>.</p>\n" ++
      "<p>Any MCP client can discover the Journal's tool schemas and call the exact same typed controllers—with the same schema validation and session rules as HTTP callers. Next: read <a href=\"/chapitres/architecture\">Architecture</a> for the full layer map, <a href=\"/chapitres/json\">JSON API &amp; MCP</a> for MCP transport details, or <a href=\"/chapitres/deploiement\">Deployment</a> to ship a standalone binary.</p>"}}
  ]}

def journal_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"journal", Unit{}}, "Votre premier projet",
    "Construisez et explorez l’application Journal (RealWorld) : comptes, articles Markdown, tags, commentaires, Auto Refresh en direct, négociation JSON et outils MCP.", [
    Book.Section{"setup", "1. Démarrer le projet", Html.Trusted{
      "<p>Le dépôt BWF inclut <strong>Journal</strong>, une application complète de publication de type RealWorld dans <code>examples/canonical/</code>. Installez les <a href=\"/fr/chapitres/installation#prerequisites\">prérequis de BWF</a> dont la commande <code>bwf</code>, npm, libpq, OpenSSL 3 et les outils serveur PostgreSQL, puis clonez le dépôt et démarrez le serveur de développement :</p>\n" ++
      "<pre><code data-language=\"shell\">git clone https://github.com/vcombey/bwf.git &amp;&amp;\n" ++
      "cd bwf/examples/canonical &amp;&amp;\n" ++
      "npm ci &amp;&amp;\n" ++
      "bwf dev</code></pre>\n" ++
      "<p>Au premier lancement, <code>bwf dev</code> initialise un cluster PostgreSQL local dans <code>.bwf/postgres</code>, applique les migrations, compile les assets CSS/JS et affiche l’URL locale.</p>\n" ++
      "<ul>\n" ++
      "<li>Si les binaires serveur PostgreSQL ne sont pas dans <code>PATH</code>, pointez <code>BWF_PG_BIN</code> vers le dossier contenant <code>postgres</code>, <code>initdb</code> et <code>pg_ctl</code> (par exemple <code>export BWF_PG_BIN=\"$(brew --prefix postgresql@18)/bin\"</code>).</li>\n" ++
      "<li>Si le port <code>18088</code> est occupé, adaptez les exemples suivants avec le port affiché par BWF.</li>\n" ++
      "</ul>\n" ++
      "<h3>Structure du projet</h3>\n" ++
      "<p>Tous les chemins mentionnés dans ce tutoriel partent de <code>examples/canonical/</code> :</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Chemin</th><th scope=\"col\">Rôle</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Migrations/000_journal_schema.sql</code></td><td>Tables PostgreSQL, contraintes, index et fonctions SQL utilitaires</td></tr>\n" ++
      "<tr><td><code>openapi.yaml</code></td><td>Routes HTTP, niveaux d’accès, schémas de requêtes/réponses et marqueurs MCP</td></tr>\n" ++
      "<tr><td><code>main.bend</code></td><td>Appelle <code>GenRoutes.dispatch_localized</code></td></tr>\n" ++
      "<tr><td><code>routes/layout.bend</code></td><td>Document partagé, navigation traduite et ressources du navigateur</td></tr>\n" ++
      "<tr><td><code>routes/not_found.bend</code>, <code>routes/error.bend</code></td><td>404 dans le layout du Journal et 500 autonome</td></tr>\n" ++
      "<tr><td><code>routes/</code></td><td>Un fichier <code>.bend</code> par verbe HTTP (<code>get.bend</code>, <code>post.bend</code>, <code>delete.bend</code>…) mêlant Typed SQL et HTML en ligne</td></tr>\n" ++
      "<tr><td><code>components/</code></td><td>Les pages d’accueil et de profil utilisent <code>components/Feed.bend</code> pour afficher les cartes d’articles et la pagination.</td></tr>\n" ++
      "<tr><td><code>Model/</code></td><td>Logique domaine partagée (<code>Draft.title</code>, validation, abonnements)</td></tr>\n" ++
      "<tr><td><code>static/</code></td><td>Feuille Tailwind, composants UI et rendu Markdown navigateur (<code>journal.mjs</code>)</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Ouvrez l’URL affichée. <code>Fixtures.sql</code> fournit cinq auteurs et vingt articles. Pour modifier un article en local, connectez-vous avec <code>camille@example.test</code> et <code>journal-demo</code>. La section <a href=\"/fr/chapitres/migrations#fixtures\">Fixtures de développement</a> explique comment réinitialiser le flux.</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/feed.png\" alt=\"Flux d’accueil du Journal affichant les articles publiés, les compteurs de favoris, les onglets Global et Following et la colonne Popular tags\" loading=\"lazy\" />\n" ++
      "  <figcaption>Le flux d’accueil du Journal sur <code>/</code> après la publication de trois articles avec tags et favoris.</figcaption>\n" ++
      "</figure>"}},

    Book.Section{"schema", "2. Concevoir le schéma PostgreSQL", Html.Trusted{
      "<p>BWF fait des migrations PostgreSQL la source de vérité unique du modèle de données. À la compilation, BWF démarre un PostgreSQL éphémère, applique les fichiers de <code>Migrations/</code>, vérifie chaque bloc <code>sql</code> contre le catalogue réel et génère les types des tables dans <code>Gen/Types.bend</code>.</p>\n" ++
      "<h3>Tables et contraintes principales</h3>\n" ++
      "<p>Dans <code>Migrations/000_journal_schema.sql</code>, les invariants — unicité, clés étrangères, limites de taille et interdiction de se suivre soi-même — sont exprimés directement en SQL :</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE users (\n" ++
      "  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),\n" ++
      "  email text NOT NULL UNIQUE,\n" ++
      "  password_hash text NOT NULL,\n" ++
      "  username text NOT NULL UNIQUE DEFAULT 'user_' || replace(gen_random_uuid()::text, '-', ''),\n" ++
      "  bio text,\n" ++
      "  image text\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE articles (\n" ++
      "  id uuid PRIMARY KEY DEFAULT pg_catalog.gen_random_uuid(),\n" ++
      "  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  title text NOT NULL CHECK (length(trim(title)) &gt; 0 AND length(title) &lt;= 200),\n" ++
      "  body text NOT NULL CHECK (length(body) &lt;= 20000),\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now(),\n" ++
      "  slug text NOT NULL UNIQUE DEFAULT gen_random_uuid()::text,\n" ++
      "  description text NOT NULL DEFAULT '',\n" ++
      "  tags text[] NOT NULL DEFAULT '{}',\n" ++
      "  updated_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");\n" ++
      "CREATE INDEX articles_timeline ON articles (created_at DESC, id DESC);\n" ++
      "CREATE INDEX articles_tags ON articles USING gin (tags);\n" ++
      "\n" ++
      "CREATE TABLE follows (\n" ++
      "  follower uuid REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  followed uuid REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (follower, followed),\n" ++
      "  CHECK (follower &lt;&gt; followed)\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE article_favorites (\n" ++
      "  user_id uuid REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  article_id uuid REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (user_id, article_id)\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE article_comments (\n" ++
      "  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,\n" ++
      "  article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 20000),\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");</code></pre>\n" ++
      "<h3>Fonctions utilitaires SQL</h3>\n" ++
      "<p>La même migration définit deux fonctions PostgreSQL utilisées à l’écriture pour générer des slugs stables et normaliser les tags directement côté base :</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE FUNCTION journal_slug(title text) RETURNS text\n" ++
      "LANGUAGE sql VOLATILE AS $$\n" ++
      "  SELECT coalesce(nullif(trim(both '-' FROM left(regexp_replace(lower(title), '[^a-z0-9]+', '-', 'g'), 80)), ''),\n" ++
      "    'article') || '-' || gen_random_uuid()::text\n" ++
      "$$;\n" ++
      "\n" ++
      "CREATE FUNCTION journal_tags(tags text) RETURNS text[]\n" ++
      "LANGUAGE sql IMMUTABLE AS $$\n" ++
      "  SELECT ARRAY(SELECT DISTINCT btrim(tag) FROM unnest(string_to_array(tags, ',')) tag\n" ++
      "    WHERE btrim(tag) &lt;&gt; '' ORDER BY btrim(tag))\n" ++
      "$$;</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Les clés primaires composées sur <code>follows</code> et <code>article_favorites</code> garantissent l’absence de doublons sans verrou applicatif.</li>\n" ++
      "<li>Typed SQL infère les types exacts — dont <code>Gen.UserId</code>, <code>Gen.ArticleId</code> et <code>text[]</code> — directement depuis ce DDL. Voir <a href=\"/fr/chapitres/migrations\">Base de données et migrations</a> et <a href=\"/fr/chapitres/relations-sql\">Relations</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"routing", "3. Définir le contrat OpenAPI et les routes", Html.Trusted{
      "<p>Chaque route du Journal est déclarée dans <code>openapi.yaml</code>. Lors du <code>bwf check</code>, BWF écrit le routeur dans <code>Gen/Routes.bend</code> et les décodeurs, les constructeurs d’URL et les types de réponse dans <code>Gen/Types.bend</code>. Dans <code>main.bend</code>, utilisez un import relatif Bend comme <code>import ./Gen/Types.bend as Gen</code>.</p>\n" ++
      "<h3>Déclarer les opérations dans <code>openapi.yaml</code></h3>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /:\n" ++
      "    get:\n" ++
      "      operationId: home\n" ++
      "      x-bwf-htmx: true\n" ++
      "      x-bwf-access: visitor\n" ++
      "      x-bwf-response-type: Feed\n" ++
      "      parameters:\n" ++
      "        - {$ref: '#/components/parameters/tag'}\n" ++
      "        - {$ref: '#/components/parameters/feed'}\n" ++
      "        - {$ref: '#/components/parameters/page'}\n" ++
      "      responses:\n" ++
      "        '200': {$ref: '#/components/responses/Page'}\n" ++
      "        '400': {$ref: '#/components/responses/400'}\n" ++
      "        '500': {$ref: '#/components/responses/500'}\n" ++
      "\n" ++
      "  /article/{slug}:\n" ++
      "    parameters:\n" ++
      "      - {$ref: '#/components/parameters/slug'}\n" ++
      "    get:\n" ++
      "      operationId: article\n" ++
      "      x-bwf-mcp: true\n" ++
      "      x-bwf-access: session\n" ++
      "      x-bwf-response-type: ArticlePage\n" ++
      "      responses:\n" ++
      "        '200':\n" ++
      "          content:\n" ++
      "            text/html: {schema: {type: string}}\n" ++
      "            application/json: {schema: {$ref: '#/components/schemas/ArticleDetails'}}\n" ++
      "        '404': {$ref: '#/components/responses/404'}\n" ++
      "        '406': {description: Neither article representation is acceptable.}\n" ++
      "        '500': {$ref: '#/components/responses/500'}\n" ++
      "\n" ++
      "  /articles:\n" ++
      "    post:\n" ++
      "      operationId: createArticle\n" ++
      "      x-bwf-access: signed-in\n" ++
      "      x-bwf-mcp: true\n" ++
      "      x-bwf-response-type: ArticlePublication\n" ++
      "      requestBody: {$ref: '#/components/requestBodies/ArticleForm'}\n" ++
      "      responses:\n" ++
      "        '201':\n" ++
      "          content:\n" ++
      "            application/json: {schema: {$ref: '#/components/schemas/PublishedArticle'}}\n" ++
      "            text/html: {schema: {type: string}}\n" ++
      "        '303': {$ref: '#/components/responses/Redirect'}\n" ++
      "        '422': {$ref: '#/components/responses/422'}</code></pre>\n" ++
      "<h3>Routes sur le système de fichiers et point d’entrée (<code>routes/</code> + <code>main.bend</code>)</h3>\n" ++
      "<p>Chaque chemin et verbe HTTP d’<code>openapi.yaml</code> correspond de façon déterministe à un fichier sous <code>routes/</code> exportant <code>action</code> et éventuellement <code>validate</code> pour les formulaires, avec <code>_param</code> pour les captures de chemin :</p>\n" ++
      "<pre><code data-language=\"text\">GET    /                                    → routes/get.bend\n" ++
      "GET    /article/{slug}                      → routes/article/_slug/get.bend\n" ++
      "DELETE /article/{slug}                      → routes/article/_slug/delete.bend\n" ++
      "POST   /articles                            → routes/articles/post.bend\n" ++
      "GET    /article/{slug}/comments             → routes/article/_slug/comments/get.bend\n" ++
      "POST   /article/{slug}/comments             → routes/article/_slug/comments/post.bend\n" ++
      "DELETE /article/{slug}/comments/{comment}   → routes/article/_slug/comments/_comment/delete.bend</code></pre>\n" ++
      "<p>Après avoir ajouté les opérations dans <code>openapi.yaml</code>, lancez <code>bwf sync</code> depuis <code>examples/canonical/</code>. BWF crée les actions manquantes et vérifie leurs signatures à la compilation. Le Journal affiche chaque erreur de champ dans un élément <code>&lt;ui-field-error&gt;</code>. Dans <code>main.bend</code>, <code>Form.inline_error</code> conserve le texte du message sans ajouter de balise.</p>\n" ++
      "<pre><code data-language=\"bend\">import ./Gen/Routes.bend as GenRoutes\n" ++
      "import bend-web-framework@0.1.2.0/Form.bend as Form\n" ++
      "\n" ++
      "def app(config: Controller.Config, request: Http.Request) -&gt; IO(Http.Response):\n" ++
      "  GenRoutes.dispatch_localized(~Form.inline_error, config, request)</code></pre>\n" ++
      "<p><code>dispatch_localized</code> lit <code>Accept-Language</code> et ajoute <code>Vary: Accept-Language</code> aux réponses HTML. Dans <code>routes/layout.bend</code>, modifiez le libellé du menu et rechargez deux pages. Elles utilisent la même fonction <code>layout</code>. Ouvrez <code>/unknown/path</code> pour voir la page de <code>not_found()</code> avec ce menu.</p>\n" ++
      "<p>Comme <code>GET /docs</code> expose le document OpenAPI compilé dans le routeur, la documentation interactive sur <code>http://127.0.0.1:18088/docs</code> reste toujours synchronisée avec le code :</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/swagger.png\" alt=\"Interface Swagger UI sur /docs listant les routes OpenAPI 3.2 du Bwf Journal\" loading=\"lazy\" />\n" ++
      "  <figcaption>Swagger UI interactif servi sur <code>/docs</code> directement depuis <code>examples/canonical/openapi.yaml</code>.</figcaption>\n" ++
      "</figure>\n" ++
      "<p>Voir <a href=\"/fr/chapitres/routage\">Routage</a> et <a href=\"/fr/chapitres/controleurs\">Contrôleurs et actions</a> pour la liste complète des extensions <code>x-bwf-*</code>.</p>"}},

    Book.Section{"feed", "4. Construire le flux d’articles", Html.Trusted{
      "<p>Le fil de <code>GET /</code> affiche dix articles par page. La requête lit une onzième ligne pour savoir s’il faut afficher le lien vers la suite. Elle remplit un <code>Gen.ArticleSummary</code> par carte et laisse le corps Markdown dans la base.</p>\n" ++
      "<h3>Projection Typed SQL dans <code>routes/get.bend</code></h3>\n" ++
      "<p>Utilisez la chaîne <code>tag</code> pour tester si le filtre est vide. La comparaison de tableaux attend un élément du type de <code>articles.tags</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}</code></pre>\n" ++
      "<pre><code data-language=\"typedsql\">rows &lt;- sql as Gen.ArticleSummary \"\"\"\n" ++
      "  SELECT a.slug, a.title, a.description, u.username,\n" ++
      "    COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS tags,\n" ++
      "    COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS \"favoritesCount\",\n" ++
      "    EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,\n" ++
      "    COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published\n" ++
      "  FROM articles a JOIN users u ON u.id = a.author_id\n" ++
      "  WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${filter_tag}::text])\n" ++
      "    AND (NOT ${following}::boolean OR EXISTS (\n" ++
      "      SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))\n" ++
      "  ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint\n" ++
      "\"\"\"</code></pre>\n" ++
      "<ul>\n" ++
      "<li>TypedSQL vérifie les colonnes à la compilation. À la lecture, le décodeur construit <code>Gen.ArticleSlug</code> et <code>Gen.Username</code> avec leurs preuves. Si une valeur en base est invalide, la lecture échoue avant le rendu.</li>\n" ++
      "<li>Quand <code>${viewer}</code> vaut <code>None{}</code> (visiteur non connecté), PostgreSQL reçoit <code>NULL</code> et les deux expressions <code>EXISTS</code> renvoient <code>false</code>.</li>\n" ++
      "<li>Lors d’une pagination htmx (<code>fragment = True{}</code>), l’action renvoie <code>Gen.Feed200Fragment{Feed.list(...)}</code> et évite la requête des tags populaires.</li>\n" ++
      "</ul>\n" ++
      "<h3>Cartes et URLs vérifiées dans <code>components/Feed.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def card(article: Gen.ArticleSummary, signed_in: Bool) -&gt; Html.Html:\n" ++
      "  Gen.ArticleSummary{+slug, Gen.ArticleTitle{title, _}, Gen.ArticleDescription{description, _}, username, tags, favorites_count, favorited, published} = article\n" ++
      "  &lt;article class=\"grid gap-2 py-4 wrap-anywhere\"&gt;\n" ++
      "    &lt;header class=\"flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)\"&gt;\n" ++
      "      &lt;div&gt;{author(username)}&lt;small class=\"ms-2\"&gt;{published}&lt;/small&gt;&lt;/div&gt;\n" ++
      "      {favorite_control(slug, Gen.encode_ArticleFavoritesCount(favorites_count), favorited, signed_in)}\n" ++
      "    &lt;/header&gt;\n" ++
      "    &lt;section&gt;\n" ++
      "      &lt;h2 class=\"text-lg font-semibold\"&gt;&lt;a href={url(\"/article/{slug}\")}&gt;{title}&lt;/a&gt;&lt;/h2&gt;\n" ++
      "      &lt;p&gt;{description}&lt;/p&gt;\n" ++
      "    &lt;/section&gt;\n" ++
      "    &lt;footer class=\"flex flex-wrap gap-2 empty:hidden\"&gt;{tag_links(tags)}&lt;/footer&gt;\n" ++
      "  &lt;/article&gt;\n" ++
      "\n" ++
      "def list(source: Source, +rows: List&lt;&amp;2, Gen.ArticleSummary&gt;, signed_in: Bool, page: U32) -&gt; Html.Html:\n" ++
      "  +more = Nat.is_gt(List.length(&amp;2, Gen.ArticleSummary, rows), 10n)\n" ++
      "  &lt;div id=\"article-feed\"&gt;{entries(rows, signed_in)}{pagination(source, page, more)}&lt;/div&gt;</code></pre>\n" ++
      "<p><code>url(\"/article/{slug}\")</code> est vérifié à la compilation contre <code>openapi.yaml</code> : renommer le chemin ou passer un mauvais type de paramètre déclenche une erreur du compilateur. Voir <a href=\"/fr/chapitres/sql-type\">Typed SQL</a>, <a href=\"/fr/chapitres/vues-html\">Vues et HTML</a> et <a href=\"/fr/chapitres/pagination\">Pagination</a>.</p>"}},

    Book.Section{"accounts", "5. Comptes et validation en ligne", Html.Trusted{
      "<p>Pour tester l’application en direct, créez deux comptes dans deux fenêtres séparées (ou une fenêtre normale et une fenêtre privée) : <code>camille</code> (<code>camille@example.test</code>) et <code>lou</code> (<code>lou@example.test</code>), avec un mot de passe d’au moins 8 caractères. Chaque formulaire <code>POST</code> reçoit automatiquement un jeton CSRF lié à la session.</p>\n" ++
      "<p>Après avoir créé le compte <code>camille</code>, saisissez ce nom dans une fenêtre privée. Attendez 400 ms. Seul le nom est vérifié. Remplacez-le par <code>lou</code> pour voir le message de disponibilité.</p>\n" ++
      "<figure class=\"guide-shot\"><img src=\"/static/guide-journal/register-preview.png\" alt=\"Journal affiche Username already taken sous camille alors que les autres champs sont vides\" loading=\"lazy\" /><figcaption>Le fragment HTML 200 met à jour le message du nom avant la soumission.</figcaption></figure>\n" ++
      "<h3>Valider, hacher et connecter (<code>routes/register/post.bend</code>)</h3>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))\n\ndef action(context: Controller.Context, account: Gen.Registration) -&gt; IO(Gen.RegisterResult(Account.BusinessError)):\n  Gen.Registration{name,email,password} = account\n  do IO&lt;Gen.RegisterResult(Account.BusinessError)&gt;:\n    hash : Result&lt;&amp;1,&amp;1,U32 &amp; String,String&gt; &lt;- Auth.hash(Gen.encode_NewPassword(password))\n    store_account(hash, context, name, email)</code></pre>\n" ++

      "<p>Saisissez un nom. Le navigateur envoie <code>BWF-Validate: username</code> sur <code>POST /register</code>. La vue renvoie le formulaire et <code>hx-select</code> en extrait le message. À la soumission, BWF rappelle <code>validate</code> avant <code>action</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def username_feedback(locale: GenMessages.Locale, status: Form.Status&lt;Gen.AccountUsernameError, Account.UsernameError&gt;) -&gt; Html.Html:\n  match status:\n    case Form.Unseen{}: &lt;&gt;&lt;/&gt;\n    case Form.Passed{}: &lt;span class=\"text-sm text-muted-foreground\"&gt;{GenMessages.username_available(locale)}&lt;/span&gt;\n    case Form.Failed{reason}:\n      &lt;ui-field-error id=\"error-username\" data-slot=\"field-error\" data-bwf-error-for=\"username\" match=\"true\" role=\"alert\"&gt;\n        &lt;strong&gt;{GenMessages.translate(locale, username_message(reason))}&lt;/strong&gt;\n      &lt;/ui-field-error&gt;</code></pre>\n" ++

      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/register-error.png\" alt=\"Formulaire d’inscription renvoyant un code 422 avec message d’erreur en ligne sous le champ Password\" loading=\"lazy\" />\n" ++
      "<figcaption>Pour ce test, les contrôles du navigateur sont désactivés afin que le serveur reçoive un mot de passe trop court. La réponse 422 conserve le nom et l’adresse. Le mot de passe reste dans le navigateur.</figcaption>\n" ++
      "</figure>\n" ++
      "<ul>\n" ++
      "<li><code>Auth.hash(Gen.encode_NewPassword(password))</code> hache le mot de passe en <code>scrypt</code> salé avant toute écriture PostgreSQL.</li>\n" ++
      "<li><code>ON CONFLICT DO NOTHING RETURNING id</code> transforme un doublon de nom ou d’e-mail en <code>Done{None{}}</code> et permet de renvoyer une erreur traduite sur le champ en HTTP <code>422</code>.</li>\n" ++
      "<li><code>Contract.SignIn</code> fait tourner le cookie de session dans <code>bwf_sessions</code> et redirige en <code>303 See Other</code>. Voir <a href=\"/fr/chapitres/authentification\">Authentification</a>, <a href=\"/fr/chapitres/validation\">Validation</a> et <a href=\"/fr/chapitres/sessions\">Sessions</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"articles", "6. Publier et modifier des articles", Html.Trusted{
      "<p>La publication d’un article (<code>POST /articles</code>) et son édition (<code>POST /editor/{slug}</code>) déclarent toutes deux <code>x-bwf-access: signed-in</code> dans <code>openapi.yaml</code>. BWF vérifie la session avant d’appeler le contrôleur et transmet un <code>Controller.SignedIn</code> typé contenant l’identifiant de l’utilisateur connecté.</p>\n" ++
      "<h3>Formulaire d’édition partagé dans <code>routes/editor/get.bend</code></h3>\n" ++
      "<p>Un seul formulaire HTML gère la création et la modification en choisissant l’URL typée d’<code>action</code> selon <code>Maybe&lt;&amp;2, Gen.ArticleSlug&gt;</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def page(locale: GenMessages.Locale, article: Maybe&lt;&amp;2, Gen.ArticleSlug&gt;,\n" ++
      "         title: Form.Field&lt;Gen.ArticleFormTitleError, Draft.Blank&gt;,\n" ++
      "         description: Form.Field&lt;Gen.ArticleFormDescriptionError, Draft.Blank&gt;,\n" ++
      "         body: Form.Field&lt;Gen.ArticleFormBodyError, Draft.Blank&gt;, tags: Form.Field&lt;Gen.ArticleFormTagsError, Empty&gt;) -&gt; Html.Html:\n" ++
      "  match article:\n" ++
      "    case None{}:\n" ++
      "      document(\"Write an article\", &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/articles\")}&gt;{fields(locale, title, description, body, tags)}&lt;/form&gt;)\n" ++
      "    case Some{slug}:\n" ++
      "      document(\"Edit article\", &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/editor/{slug}\")}&gt;{fields(locale, title, description, body, tags)}&lt;/form&gt;)</code></pre>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/editor.png\" alt=\"Éditeur d’article du Journal rempli avec un titre, une description, un corps Markdown et des tags\" loading=\"lazy\" />\n" ++
      "  <figcaption>L’éditeur d’article sur <code>/editor</code> rempli avec un brouillon Markdown et des tags séparés par des virgules.</figcaption>\n" ++
      "</figure>\n" ++
      "<h3>Insérer et rediriger avec un type vérifié (<code>routes/articles/post.bend</code>)</h3>\n" ++
      "<p>Un POST avec <code>BWF-Validate: title</code> vérifie uniquement le titre. Lors de la publication, BWF vérifie tous les champs puis appelle le même <code>validate</code>. Journal retire les espaces autour du titre et de la description et conserve l’indentation du Markdown. Seul un formulaire valide atteint <code>action</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.SignedIn, input: Gen.CreateArticleInput) -&gt; IO(Gen.CreateArticleValidation(Draft.BusinessError)):\n" ++
      "  Gen.fields_CreateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,\n" ++
      "    Form.keep(~Maybe&lt;&amp;2, Gen.ArticleFormTags&gt;, ~Empty))</code></pre>\n" ++
      "<pre><code data-language=\"typedsql\">def action(context: Controller.SignedIn, format: Accept.Representation, input: Gen.ArticleForm) -&gt; Action.Task&lt;Gen.ArticlePublicationResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  Gen.ArticleForm{+title, description, body, tags} = input\n" ++
      "  do Action.Task:\n" ++
      "    article &lt;- sql as Gen.PublishedArticle \"\"\"\n" ++
      "      INSERT INTO articles (slug, author_id, title, description, body, tags)\n" ++
      "      VALUES\n" ++
      "        (\n" ++
      "          journal_slug(${title}),\n" ++
      "          ${author},\n" ++
      "          ${title},\n" ++
      "          ${description},\n" ++
      "          ${body},\n" ++
      "          journal_tags(COALESCE(${tags}, ''))\n" ++
      "        )\n" ++
      "      RETURNING slug\n" ++
      "    \"\"\"\n" ++
      "    return created(format, article)</code></pre>\n" ++
      "<p>TypedSQL vérifie que <code>RETURNING slug</code> correspond à <code>PublishedArticle</code> et valide le slug selon le schéma <code>ArticleSlug</code>. Le contrat de publication ne déclare aucune 404. Si l’insertion ne renvoie aucune ligne, si le slug est invalide ou si la requête échoue, BWF renvoie une 500 avant d’appeler <code>created</code>.</p>\n" ++
      "<p>Pour les navigateurs (<code>Accept.Html{}</code>), <code>created</code> renvoie <code>Gen.ArticlePublication303{Contract.To{url(\"/article/{slug}\")}}</code>. Pour les clients JSON (<code>Accept.Json{}</code>), le même contrôleur renvoie <code>201 Created</code> avec <code>{\"slug\": \"...\"}</code>.</p>\n" ++
      "<h3>Contrôler la propriété directement en SQL (<code>routes/editor/_slug/post.bend</code>)</h3>\n" ++
      "<p>Modifier un article ne change jamais son slug et vérifie l’auteur directement dans la clause <code>WHERE</code>, sans lecture préalable séparée :</p>\n" ++
      "<pre><code data-language=\"typedsql\">def action(context: Controller.SignedIn, address: Gen.ArticleSlug, input: Gen.ArticleForm) -&gt; Action.Task&lt;Gen.ArticleEditResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  Gen.ArticleForm{title, description, body, tags} = input\n" ++
      "  +slug = address\n" ++
      "  do Action.Task:\n" ++
      "    _ &lt;- sql \"\"\"\n" ++
      "      UPDATE articles\n" ++
      "      SET\n" ++
      "        title = ${title},\n" ++
      "        description = ${description},\n" ++
      "        body = ${body},\n" ++
      "        tags = journal_tags (COALESCE(${tags}, '')),\n" ++
      "        updated_at = now()\n" ++
      "      WHERE\n" ++
      "        slug = ${slug}\n" ++
      "        AND author_id = ${author}\n" ++
      "      RETURNING\n" ++
      "        slug\n" ++
      "    \"\"\"\n" ++
      "    return redirect(url(\"/article/{slug}\"))</code></pre>\n" ++
      "<p>Journal déclare <code>x-bwf-error-page: true</code> sur ses réponses 404 et 500 communes. Si l’article est absent ou appartient à un autre auteur, la mise à jour ne renvoie aucune ligne. Le navigateur reçoit <code>not_found.bend</code> dans le layout du Journal. Un client JSON reçoit <code>{\"statusCode\":404,\"message\":\"Not found\"}</code>. En cas de panne SQL, BWF utilise <code>error.bend</code> en HTML et un message générique en JSON.</p>\n"}},

    Book.Section{"live", "7. Commentaires, Markdown et Auto Refresh en direct", Html.Trusted{
      "<p>La page article (<code>GET /article/{slug}</code>) combine trois mécanismes BWF : <code>Action.Task</code> pour court-circuiter les erreurs <code>404</code>/<code>500</code>, le rendu Markdown dans le navigateur et <strong>Auto Refresh</strong> piloté par PostgreSQL pour synchroniser commentaires, éditions et favoris sans effacer un brouillon en cours de saisie.</p>\n" ++
      "<h3>Filtre de rafraîchissement typé dans <code>routes/article/_slug/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def should_refresh(address: String, article: Gen.ArticleId,\n" ++
      "                   articles: Gen.change_list(Gen.table.Article{}),\n" ++
      "                   comments: Gen.change_list(Gen.table.ArticleComment{}),\n" ++
      "                   favorites: Gen.change_list(Gen.table.ArticleFavorite{}),\n" ++
      "                   users: Gen.change_list(Gen.table.User{}),\n" ++
      "                   follows: Gen.change_list(Gen.table.Follow{})) -&gt; Bool:\n" ++
      "  match favorites users follows:\n" ++
      "    case Nil{} Nil{} Nil{}:\n" ++
      "      Gen.any_change(~Gen.table.Article{}, ~String, ~(key =&gt; row =&gt; matches_address(key, Gen.Article.slug(row))), address, articles) ||\n" ++
      "        Gen.any_change(~Gen.table.ArticleComment{}, ~Gen.ArticleId, ~comment_matches, article, comments)\n" ++
      "    case _ _ _: True{}\n" ++
      "\n" ++
      "def article_filter(slug: Gen.ArticleSlug, article: Gen.ArticleId) -&gt; Refresh.Filter:\n" ++
      "  Gen.ArticleSlug{address, _} = slug\n" ++
      "  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{},\n" ++
      "    Gen.table.ArticleFavorite{}, Gen.table.User{}, Gen.table.Follow{}],\n" ++
      "    should_refresh(address, article))\n" ++
      "\n" ++
      "def html(viewer: Maybe&lt;&amp;2, Gen.UserId&gt;, +address: Gen.ArticleSlug) -&gt; Action.Task&lt;Gen.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;:\n" ++
      "  -R = Gen.ArticlePageResponse&lt;Accept.Html{}&gt;\n" ++
      "  do Action.Task:\n" ++
      "    id &lt;- sql \"\"\"\n" ++
      "      SELECT id FROM articles WHERE slug = ${address}\n" ++
      "    \"\"\"\n" ++
      "    Action.Task{do IO&lt;Result&lt;&amp;1, &amp;1, R, R&gt;&gt;:\n" ++
      "      reply : R &lt;- Live.autoRefreshWith(R,\n" ++
      "        article_filter(address, id), Gen.ArticlePageUnchanged{}, load_view(viewer, Accept.Html{}, address))\n" ++
      "      return Done{reply}}</code></pre>\n" ++
      "<h3>Charger le formulaire depuis l’article</h3>\n" ++
      "<p>Dans <code>routes/article/_slug/get.bend</code>, gardez le corps Markdown et la liste des commentaires. Pour un lecteur connecté, affichez ce lien au-dessus de la liste. Sans JavaScript, il ouvre la page du formulaire. Avec htmx, le formulaire remplace le lien.</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;div class=\"prose prose-neutral dark:prose-invert whitespace-pre-wrap wrap-anywhere\"\n     hx-disable=\"true\" data-markdown=\"true\"&gt;{body}&lt;/div&gt;\n\n&lt;div id={\"comment-slot-\" ++ Gen.encode_ArticleSlug(slug)} hx-preserve=\"true\"&gt;\n  &lt;a\n    href={url(\"/article/{slug}/comments\")}\n    hx-get={url(\"/article/{slug}/comments\")}\n    hx-trigger=\"load\"\n    hx-select=\"#comment-form\"\n    hx-swap=\"outerHTML ignoreTitle:true\"\n    hx-push-url=\"false\"\n  &gt;Write a comment&lt;/a&gt;\n&lt;/div&gt;</code></pre>\n" ++
      "<p>Ajoutez le GET à côté du POST dans <code>routes/article/_slug/comments/get.bend</code>. Donnez au formulaire l’identifiant <code>comment-form</code> pour que <code>hx-select</code> puisse l’extraire. L’action reçoit directement l’état du champ.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(locale: GenMessages.Locale, context: Controller.SignedIn, +slug: Gen.ArticleSlug,\n           form: Gen.CommentView&lt;Draft.CommentBusinessError&gt;) -&gt; IO(Gen.MemberPageResponse):\n  Gen.CommentView{+field} = form\n  Form.Field{_, status} = field\n  +error = comment_error(locale, status)\n  do IO&lt;Gen.MemberPageResponse&gt;:\n    return Gen.MemberPage200{&lt;&gt;\n      &lt;head&gt;&lt;title&gt;Write a comment&lt;/title&gt;&lt;/head&gt;\n      &lt;a href={url(\"/article/{slug}\")}&gt;Back to article&lt;/a&gt;\n      &lt;form\n        id=\"comment-form\"\n        hx-push-url=\"false\"\n        hx-target=\"this\"\n        hx-swap=\"none\"\n        data-bwf-form-error=\"journal-form-error\"\n        data-bwf-clear-on-204=\"body\"\n        method=\"post\"\n        action={url(\"/article/{slug}/comments\")}\n      &gt;\n        &lt;section class=\"grid gap-4\"&gt;\n          &lt;ui-field data-slot=\"field\"&gt;\n            &lt;ui-field-label id=\"article-body-label\" data-slot=\"field-label\"&gt;\n              &lt;label for=\"article-body\"&gt;Write a comment&lt;/label&gt;\n            &lt;/ui-field-label&gt;\n            &lt;ui-textarea&gt;&lt;textarea data-slot=\"textarea\" id=\"article-body\" name=\"body\" rows=\"3\"&gt;{Form.value(~Gen.CommentFormBodyError, ~Draft.Blank, field)}&lt;/textarea&gt;&lt;/ui-textarea&gt;\n            {@Text.choose(Html.Html, Maybe.is_none(&amp;2, String, error), &lt;&gt;&lt;/&gt;,\n              &lt;ui-field-error id=\"error-body\" data-slot=\"field-error\" data-bwf-error-for=\"body\" match=\"true\" role=\"alert\"&gt;\n                {Text.value_or(error, \"\")}\n              &lt;/ui-field-error&gt;)}\n          &lt;/ui-field&gt;\n          &lt;ui-button&gt;\n            &lt;button data-slot=\"button\" data-variant=\"solid\" type=\"submit\" class=\"justify-self-start\"&gt;Post comment&lt;/button&gt;\n          &lt;/ui-button&gt;\n        &lt;/section&gt;\n      &lt;/form&gt;\n    &lt;/&gt;}</code></pre>\n" ++
      "<ul>\n" ++
      "<li><code>static/journal.mjs</code> convertit les blocs <code>data-markdown=\"true\"</code> via <code>marked</code>, nettoie le HTML avec <code>DOMPurify</code> et se relance à chaque événement <code>bwf:refresh</code>.</li>\n" ++
      "<li>Ajouter ou retirer un favori, suivre ou ne plus suivre un auteur, publier ou supprimer un commentaire renvoie toujours <code>204 No Content</code> en cas de succès, avec ou sans htmx. Ces actions ne prennent aucun paramètre <code>fragment</code>. Auto Refresh utilise JavaScript pour actualiser la page.</li>\n" ++
      "<li>L’attribut <code>data-bwf-clear-on-204=\"body\"</code> vide le champ de l’auteur tandis que PostgreSQL déclenche Auto Refresh pour mettre à jour la liste des commentaires chez tous les lecteurs.</li>\n" ++
      "<li>En cas de <code>422</code>, <code>Form.value</code> conserve la saisie et le formulaire affiche le message d’erreur traduit sous le commentaire.</li>\n" ++
      "<li><code>hx-delete={url(\"/article/{slug}/comments/{comment}\")}</code> est vérifié par rapport à <code>DELETE /article/{slug}/comments/{comment}</code> dans <code>openapi.yaml</code> (géré par <code>routes/article/_slug/comments/_comment/delete.bend</code>) et envoie automatiquement le jeton CSRF de la session.</li>\n" ++
      "</ul>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/article.png\" alt=\"Page d’article du Journal affichant le Markdown rendu, les boutons d’édition de l’autrice, les favoris, le formulaire de commentaire et les réponses de Camille et Lou\" loading=\"lazy\" />\n" ++
      "  <figcaption>La page article vue par Camille : Markdown rendu, commandes d’édition et commentaires (seul le commentaire de Camille affiche <strong>Delete comment</strong>).</figcaption>\n" ++
      "</figure>\n" ++
      "<h3>Tester Auto Refresh entre deux fenêtres</h3>\n" ++
      "<ol>\n" ++
      "<li>Ouvrez la même URL d’article dans la fenêtre de Camille et dans la fenêtre privée de Lou.</li>\n" ++
      "<li>Chez Camille, commencez à taper une réponse dans <strong>Write a comment</strong> sans l’envoyer.</li>\n" ++
      "<li>Chez Lou, publiez un commentaire. Le commentaire de Lou apparaît en direct dans la fenêtre de Camille tandis que son brouillon reste intact dans le champ.</li>\n" ++
      "</ol>\n" ++
      "<p>Voir <a href=\"/fr/chapitres/auto-refresh\">Auto Refresh</a> et <a href=\"/fr/chapitres/htmx\">htmx</a> pour le morphing DOM et la reconnexion.</p>"}},

    Book.Section{"api-mcp", "8. API JSON et MCP", Html.Trusted{
      "<p>Comme <code>GET /article/{slug}</code> déclare à la fois <code>text/html</code> et <code>application/json</code> dans <code>openapi.yaml</code>, le contrôleur aiguille sur <code>Accept.Representation</code> et sert le JSON depuis la même URL sans dupliquer les routes ni les requêtes.</p>\n" ++
      "<h3>Négociation de contenu via <code>Accept</code></h3>\n" ++
      "<pre><code data-language=\"shell\">curl -i -H 'Accept: application/json' \\\n" ++
      "  \"http://127.0.0.1:18088/article/&lt;slug&gt;\"</code></pre>\n" ++
      "<pre><code data-language=\"json\">{\n" ++
      "  \"slug\": \"building-the-journal-app-with-bend-and-typed-sql-...\",\n" ++
      "  \"title\": \"Building the Journal app with Bend and Typed SQL\",\n" ++
      "  \"description\": \"Tracing a full request from OpenAPI route contracts through PostgreSQL queries and HTML views.\",\n" ++
      "  \"body\": \"## One contract from HTTP to SQL\\n...\",\n" ++
      "  \"author\": { \"username\": \"camille\", \"following\": false },\n" ++
      "  \"tagList\": [\"architecture\", \"bend\", \"typedsql\"],\n" ++
      "  \"favoritesCount\": 2,\n" ++
      "  \"favorited\": false\n" ++
      "}</code></pre>\n" ++
      "<h3>Exposer des opérations en outils MCP</h3>\n" ++
      "<p>Dans <code>openapi.yaml</code>, le Journal marque <code>GET /article/{slug}</code>, <code>QUERY /articles</code> et <code>POST /articles</code> avec <code>x-bwf-mcp: true</code>. Le routeur généré expose ces trois outils sur <code>/mcp</code>.</p>\n" ++
      "<p>Tout client MCP découvre les schémas d’outils du Journal et exécute exactement les mêmes contrôleurs typés, avec les mêmes règles de validation et de session qu’en HTTP. Suite : lisez <a href=\"/fr/chapitres/architecture\">Architecture</a> pour la vue d’ensemble, <a href=\"/fr/chapitres/json\">API JSON et MCP</a> pour le transport MCP, ou <a href=\"/fr/chapitres/deploiement\">Déploiement</a> pour livrer un binaire autonome.</p>"}}
  ]}
