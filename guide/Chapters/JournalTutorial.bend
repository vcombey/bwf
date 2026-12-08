import Base
import ../../libs/html/Html.bend as Html
import ../Guide.openapi.yaml as Api
import ../Book.bend as Book

def journal() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"journal", Unit{}}, "Your First Project",
    "Build and explore the Journal RealWorld app: accounts, Markdown articles, tags, comments, live Auto Refresh, JSON content negotiation, and MCP tools.", [
    Book.Section{"setup", "1. Starting the Project", Html.Trusted{
      "<p>The BWF repository ships with <strong>Journal</strong>, a full RealWorld-style publishing application under <code>examples/canonical/</code>. Install the <a href=\"/chapitres/installation#prerequisites\">BWF prerequisites</a> (Bun, Clang, Node.js 20+, libpq, OpenSSL 3, and PostgreSQL server tools), then clone and start the dev server:</p>\n" ++
      "<pre><code data-language=\"shell\">git clone https://github.com/vcombey/bwf.git &amp;&amp;\n" ++
      "cd bwf &amp;&amp;\n" ++
      "npm ci &amp;&amp;\n" ++
      "./scripts/bwf dev</code></pre>\n" ++
      "<p>On first launch, <code>./scripts/bwf dev</code> installs the pinned Bend compiler, initializes a local PostgreSQL cluster in <code>.bwf/postgres</code>, runs migrations, builds CSS and JS assets, and starts listening on <code>http://127.0.0.1:18088</code>.</p>\n" ++
      "<ul>\n" ++
      "<li>If PostgreSQL server binaries are not on <code>PATH</code>, point <code>BWF_PG_BIN</code> at the directory containing <code>postgres</code>, <code>initdb</code>, and <code>pg_ctl</code> (for example <code>export BWF_PG_BIN=\"$(brew --prefix postgresql@18)/bin\"</code>).</li>\n" ++
      "<li>If port <code>18088</code> is busy, run <code>BWF_PORT=18089 ./scripts/bwf dev</code>.</li>\n" ++
      "</ul>\n" ++
      "<h3>Project layout</h3>\n" ++
      "<p>All paths in the rest of this tutorial live under <code>examples/canonical/</code>:</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Path</th><th scope=\"col\">Role</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Migrations/007_journal_schema.sql</code></td><td>PostgreSQL tables, constraints, indexes, and SQL helper functions</td></tr>\n" ++
      "<tr><td><code>openapi.yaml</code></td><td>HTTP routes, access levels, request/response schemas, and MCP flags</td></tr>\n" ++
      "<tr><td><code>main.bend</code></td><td>Explicit entry point: shared layout, error pages, locale negotiation, and <code>Router.dispatch_with_form_theme</code></td></tr>\n" ++
      "<tr><td><code>routes/</code></td><td>One <code>.bend</code> file per HTTP verb (<code>get.bend</code>, <code>post.bend</code>, <code>delete.bend</code>, …) with Typed SQL and inline HTML together, plus shared companion helpers like <code>routes/Feed.bend</code></td></tr>\n" ++
      "<tr><td><code>Model/</code></td><td>Shared domain helpers (<code>Draft.prepare</code>, validation, viewer identity)</td></tr>\n" ++
      "<tr><td><code>static/</code></td><td>Tailwind stylesheet, UI components, and client Markdown renderer (<code>journal.mjs</code>)</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Open <code>http://127.0.0.1:18088/</code>. A fresh database starts with an empty feed; to verify hot recompilation, edit the <code>Journal</code> heading in <code>routes/get.bend</code>, save, and reload. Once articles are published, the home feed displays them alongside favorite counts and popular tags:</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/feed.png\" alt=\"Journal home feed showing published articles, favorite counters, Global and Following toggles, and Popular tags sidebar\" loading=\"lazy\" />\n" ++
      "  <figcaption>The Journal home feed at <code>/</code> after publishing three articles with tags and favorites.</figcaption>\n" ++
      "</figure>"}},

    Book.Section{"schema", "2. Designing the Database Schema", Html.Trusted{
      "<p>BWF treats PostgreSQL migrations as the single source of truth for your data model. At compile time, BWF boots a scratch PostgreSQL instance, applies every file in <code>Migrations/</code>, verifies every <code>sql</code> block against the live catalog, and generates typed table modules in <code>Bwf.Db</code>.</p>\n" ++
      "<h3>Core tables and constraints</h3>\n" ++
      "<p>In <code>Migrations/007_journal_schema.sql</code>, integrity rules—uniqueness, foreign keys, length checks, and self-follow guards—live directly in SQL:</p>\n" ++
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
      "  updated_at timestamptz NOT NULL DEFAULT now(),\n" ++
      "  legacy_id text UNIQUE\n" ++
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
      "<li>Typed SQL infers exact column types—including <code>Sql.Id&lt;\"users\"&gt;</code>, <code>Sql.Id&lt;\"articles\"&gt;</code>, and <code>text[]</code>—directly from these DDL statements. See <a href=\"/chapitres/migrations\">Database &amp; Migrations</a> and <a href=\"/chapitres/relations-sql\">Relationships</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"routing", "3. Defining the OpenAPI Contract &amp; Routes", Html.Trusted{
      "<p>Every route in the Journal is declared in <code>openapi.yaml</code>. Importing <code>./openapi.yaml as Api</code> in Bend generates the router, request/form decoders, typed <code>url(...)</code> builders for HTML views, and exact response unions for every controller.</p>\n" ++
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
      "            application/json: {schema: {$ref: '#/components/schemas/Article'}}\n" ++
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
      "<p>Each path and HTTP verb in <code>openapi.yaml</code> maps deterministically to one file under <code>routes/</code> exporting <code>def action(...)</code>, using <code>_param</code> for path captures:</p>\n" ++
      "<pre><code data-language=\"text\">GET    /                                    → routes/get.bend\n" ++
      "GET    /article/{slug}                      → routes/article/_slug/get.bend\n" ++
      "DELETE /article/{slug}                      → routes/article/_slug/delete.bend\n" ++
      "POST   /articles                            → routes/articles/post.bend\n" ++
      "DELETE /article/{slug}/comments/{comment}   → routes/article/_slug/comments/_comment/delete.bend</code></pre>\n" ++
      "<p>After adding routes to <code>openapi.yaml</code>, run <code>../../scripts/bwf sync</code> from <code>examples/canonical/</code> to generate missing files with their typed <code>action</code> signatures. In <code>main.bend</code>, import <code>./routes as Routes</code> and mount <code>Routes.endpoints()</code> — BWF generates the exhaustive router internally at build time and fails if any route file is missing, orphaned, or mistyped:</p>\n" ++
      "<pre><code data-language=\"bend\">import ./routes as Routes\n" ++
      "\n" ++
      "Router.dispatch_with_form_theme(\n" ++
      "  ~Config.field_error,\n" ++
      "  body =&gt; default_layout(locale, body),\n" ++
      "  error_views(),\n" ++
      "  Routes.endpoints(),\n" ++
      "  config,\n" ++
      "  request)</code></pre>\n" ++
      "<p>Because <code>GET /docs</code> serves the exact OpenAPI document compiled into the router, interactive documentation at <code>http://127.0.0.1:18088/docs</code> can never drift from the implementation:</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/swagger.png\" alt=\"Swagger UI at /docs listing the Bwf Journal OpenAPI 3.2 endpoints\" loading=\"lazy\" />\n" ++
      "  <figcaption>Interactive Swagger UI served from <code>/docs</code>, generated directly from <code>examples/canonical/openapi.yaml</code>.</figcaption>\n" ++
      "</figure>\n" ++
      "<p>See <a href=\"/chapitres/routage\">Routing</a> and <a href=\"/chapitres/controleurs\">Controller &amp; Actions</a> for the full list of <code>x-bwf-*</code> extensions.</p>"}},

    Book.Section{"feed", "4. Building the Article Feed", Html.Trusted{
      "<p><code>GET /</code> dispatches to <code>routes/get.bend</code>. One Typed SQL query projects directly into the generated <code>Api.ArticleView</code> record—computing per-viewer <code>following</code> and <code>favorited</code> flags with <code>EXISTS</code> subqueries—and fetches <code>LIMIT 11</code> rows so the view knows whether a next page exists without a second <code>COUNT(*)</code> query.</p>\n" ++
      "<h3>Typed SQL projection in <code>routes/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"typedsql\">rows &lt;- sql as Api.ArticleView \"\"\"\n" ++
      "  SELECT a.slug AS \"article.slug\", a.title AS \"article.title\",\n" ++
      "    a.description AS \"article.description\", ''::text AS \"article.body\",\n" ++
      "    u.username AS \"article.author.username\",\n" ++
      "    EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id\n" ++
      "            AND f.follower = ${viewer}) AS \"article.author.following\",\n" ++
      "    COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS \"article.tagList\",\n" ++
      "    COALESCE((SELECT count(*) FROM article_favorites f\n" ++
      "              WHERE f.article_id = a.id), 0) AS \"article.favoritesCount\",\n" ++
      "    EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id\n" ++
      "            AND f.user_id = ${viewer}) AS \"article.favorited\",\n" ++
      "    COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,\n" ++
      "    false AS owner\n" ++
      "  FROM articles a JOIN users u ON u.id = a.author_id\n" ++
      "  WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${tag}::text])\n" ++
      "    AND (NOT ${following}::boolean OR EXISTS (\n" ++
      "      SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))\n" ++
      "  ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint\n" ++
      "\"\"\"</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Dotted column aliases like <code>\"article.author.username\"</code> populate nested fields of <code>Api.ArticleView</code> and are checked against PostgreSQL types at compile time.</li>\n" ++
      "<li>When <code>${viewer}</code> is <code>None{}</code> (signed-out visitor), PostgreSQL receives <code>NULL</code> and both <code>EXISTS</code> expressions cleanly evaluate to <code>false</code>.</li>\n" ++
      "<li>For htmx pagination clicks (<code>fragment = True{}</code>), the action returns <code>Api.Feed200Fragment{Feed.list(...)}</code> and skips the popular-tags query.</li>\n" ++
      "</ul>\n" ++
      "<h3>Rendering cards and checked URLs in <code>routes/Feed.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def article_link(result: Result&lt;&amp;2, &amp;2, String, Api.ArticleSlug&gt;, title: String) -&gt; Html.Html:\n" ++
      "  match result:\n" ++
      "    case Done{slug}: &lt;a href={url(\"/article/{slug}\")}&gt;{title}&lt;/a&gt;\n" ++
      "    case Fail{_}: &lt;span&gt;{title}&lt;/span&gt;\n" ++
      "\n" ++
      "def card(article: Api.ArticleView, signed_in: Bool) -&gt; Html.Html:\n" ++
      "  Api.ArticleView{Api.Article{+slug, title, description, _,\n" ++
      "    Api.ArticleAuthor{username, _}, tags, favorites_count, favorited}, published, _} = article\n" ++
      "  &lt;article class=\"grid gap-2 py-4 wrap-anywhere\"&gt;\n" ++
      "    &lt;header class=\"flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)\"&gt;\n" ++
      "      &lt;div&gt;{author(username)}&lt;small class=\"ms-2\"&gt;{published}&lt;/small&gt;&lt;/div&gt;\n" ++
      "      {favorite_article(Api.make_ArticleSlug(slug),\n" ++
      "        Api.encode_ArticleFavoritesCount(favorites_count), favorited, signed_in)}\n" ++
      "    &lt;/header&gt;\n" ++
      "    &lt;section&gt;\n" ++
      "      &lt;h2 class=\"text-lg font-semibold\"&gt;{article_link(Api.make_ArticleSlug(slug), title)}&lt;/h2&gt;\n" ++
      "      &lt;p&gt;{description}&lt;/p&gt;\n" ++
      "    &lt;/section&gt;\n" ++
      "    &lt;footer class=\"flex flex-wrap gap-2 empty:hidden\"&gt;{tag_links(tags)}&lt;/footer&gt;\n" ++
      "  &lt;/article&gt;\n" ++
      "\n" ++
      "def list(destination: Api.Destination, +rows: List&lt;&amp;2, Api.ArticleView&gt;, signed_in: Bool, page: U32) -&gt; Html.Html:\n" ++
      "  +more = Nat.is_gt(List.length(&amp;2, Api.ArticleView, rows), 10n)\n" ++
      "  &lt;div id=\"article-feed\"&gt;{entries(rows, signed_in)}{pagination(destination, page, more)}&lt;/div&gt;</code></pre>\n" ++
      "<p><code>url(\"/article/{slug}\")</code> is checked at compile time against <code>openapi.yaml</code>: renaming the path or passing the wrong parameter type is a compiler error. See <a href=\"/chapitres/sql-type\">Typed SQL</a>, <a href=\"/chapitres/vues-html\">Views &amp; HTML</a>, and <a href=\"/chapitres/pagination\">Pagination</a>.</p>"}},

    Book.Section{"accounts", "5. Accounts &amp; Inline Form Validation", Html.Trusted{
      "<p>To test the app interactively, register two accounts in separate browser windows (or a normal window and a private window): <code>camille</code> (<code>camille@example.test</code>) and <code>lou</code> (<code>lou@example.test</code>), each with a password of at least 8 characters. Every <code>POST</code> form automatically includes a session-bound CSRF token injected by BWF.</p>\n" ++
      "<h3>Validating, hashing, and signing in (<code>routes/register/post.bend</code>)</h3>\n" ++
      "<pre><code data-language=\"bend\">def registered(result: Sql.Outcome(Maybe&lt;&amp;2, Sql.Id&lt;\"users\"&gt;&gt;), context: Controller.Context) -&gt; IO(Api.RegisterResponse):\n" ++
      "  match result:\n" ++
      "    case Fail{_}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;: return Api.Register500{\"Request failed\"}\n" ++
      "    case Done{Some{Sql.Id{id}}}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        return Api.Register303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}}\n" ++
      "    case Done{None{}}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        return Api.Register409{\"Username or email is already in use\"}\n" ++
      "\n" ++
      "def store_account(result: Result&lt;&amp;1, &amp;1, U32 &amp; String, String&gt;, context: Controller.Context, username: String, email: String) -&gt; IO(Api.RegisterResponse):\n" ++
      "  match result:\n" ++
      "    case Fail{_}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;: return Api.Register500{\"Request failed\"}\n" ++
      "    case Done{hash}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        row &lt;- sql \"\"\"\n" ++
      "          INSERT INTO users (username, email, password_hash)\n" ++
      "          VALUES (${username}, ${email}, ${hash})\n" ++
      "          ON CONFLICT DO NOTHING RETURNING id\n" ++
      "        \"\"\"\n" ++
      "        registered(row, context)\n" ++
      "\n" ++
      "def register_valid(state: Form.State&lt;Api.Registration&gt;, fragment: Bool, context: Controller.Context) -&gt; IO(Api.RegisterResponse):\n" ++
      "  match state:\n" ++
      "    case Form.State{Api.Registration{username, email, password}, Nil{}}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        hash : Result&lt;&amp;1, &amp;1, U32 &amp; String, String&gt; &lt;- Auth.hash(password)\n" ++
      "        store_account(hash, context, String.trim(username), Validation.normalize_email(email))\n" ++
      "    case invalid:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        return rejected(fragment, Register.registration_form(invalid))\n" ++
      "\n" ++
      "def action(context: Controller.Context, fragment: Bool, input: Api.Registration) -&gt; IO(Api.RegisterResponse):\n" ++
      "  Api.Registration{+name, +address, +password} = input\n" ++
      "  errors = List.concat(&amp;2, Form.FieldError&lt;Api.Registration&gt;, [\n" ++
      "    error_when(Validation.valid_username(String.trim(name)), Api.RegistrationFieldUsername{}, \"Enter a valid username\"),\n" ++
      "    error_when(Validation.valid_email(Validation.normalize_email(address)), Api.RegistrationFieldEmail{}, \"Enter a valid email address\"),\n" ++
      "    error_when(Validation.valid_password(password), Api.RegistrationFieldPassword{}, \"Use a password of 8 to 256 characters\")])\n" ++
      "  register_valid(Form.State{Api.Registration{name, address, password}, errors}, fragment, context)</code></pre>\n" ++
      "<h3>Binding field errors in <code>routes/register/get.bend</code></h3>\n" ++
      "<p><code>Form.render</code> rewrites the rendered HTML tree, attaching <code>aria-invalid</code> and each field error message to the matching <code>name=\"...\"</code> input while preserving the reader's submitted username and email:</p>\n" ++
      "<pre><code data-language=\"bend\">def registration_form(state: Form.State&lt;Api.Registration&gt;) -&gt; Html.Html:\n" ++
      "  Form.render(~Api.Registration, state, registration_fields)</code></pre>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/register-error.png\" alt=\"Registration form returning HTTP 422 with inline error message under the Password field\" loading=\"lazy\" />\n" ++
      "  <figcaption>A <code>422 Unprocessable Content</code> response from <code>POST /register</code>: username and email stay populated while <code>Form.render</code> highlights the invalid password field.</figcaption>\n" ++
      "</figure>\n" ++
      "<ul>\n" ++
      "<li><code>Auth.hash(password)</code> hashes passwords with salted <code>scrypt</code> before touching PostgreSQL.</li>\n" ++
      "<li><code>ON CONFLICT DO NOTHING RETURNING id</code> turns duplicate emails or usernames into <code>Done{None{}}</code> and HTTP <code>409</code> without race conditions.</li>\n" ++
      "<li><code>Contract.SignIn</code> rotates the session cookie in <code>bwf_sessions</code> and redirects with <code>303 See Other</code>. See <a href=\"/chapitres/authentification\">Authentication</a>, <a href=\"/chapitres/validation\">Validation</a>, and <a href=\"/chapitres/sessions\">Session</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"articles", "6. Creating &amp; Editing Articles", Html.Trusted{
      "<p>Both publishing a new article (<code>POST /articles</code>) and editing an existing one (<code>POST /editor/{slug}</code>) declare <code>x-bwf-access: signed-in</code> in <code>openapi.yaml</code>. BWF verifies the session before calling the controller and passes a typed <code>Controller.SignedIn</code> value containing the authenticated user ID.</p>\n" ++
      "<h3>Shared editor form in <code>routes/editor/get.bend</code></h3>\n" ++
      "<p>One HTML form handles both creation and editing by switching its typed <code>action</code> URL on <code>Maybe&lt;&amp;2, Api.ArticleSlug&gt;</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def form(article: Maybe&lt;&amp;2, Api.ArticleSlug&gt;, title: String, description: String, body: String, tags: String) -&gt; Html.Html:\n" ++
      "  match article:\n" ++
      "    case None{}:\n" ++
      "      &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/articles\")}&gt;\n" ++
      "        {fields(title, description, body, tags)}\n" ++
      "      &lt;/form&gt;\n" ++
      "    case Some{slug}:\n" ++
      "      &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/editor/{slug}\")}&gt;\n" ++
      "        {fields(title, description, body, tags)}\n" ++
      "      &lt;/form&gt;</code></pre>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/editor.png\" alt=\"Journal article editor filled with a title, description, Markdown body, and comma-separated tags\" loading=\"lazy\" />\n" ++
      "  <figcaption>The article editor at <code>/editor</code> with a Markdown draft and comma-separated tags ready to publish.</figcaption>\n" ++
      "</figure>\n" ++
      "<h3>Inserting and returning a typed redirect (<code>routes/articles/post.bend</code>)</h3>\n" ++
      "<pre><code data-language=\"typedsql\">def publish(prepared: Maybe&lt;&amp;2, Api.ArticleForm&gt;, context: Controller.SignedIn, format: Accept.Representation) -&gt; IO(Api.ArticlePublicationResponse&lt;format&gt;):\n" ++
      "  match prepared:\n" ++
      "    case None{}:\n" ++
      "      do IO&lt;Api.ArticlePublicationResponse&lt;format&gt;&gt;:\n" ++
      "        return Api.ArticlePublication422{\"Title, description and body are required and must fit their length limits\"}\n" ++
      "    case Some{Api.ArticleForm{+title, description, body, topics}}:\n" ++
      "      Controller.SignedIn{_, raw_user, _} = context\n" ++
      "      +author = {Sql.Id{raw_user} : Sql.Id&lt;\"users\"&gt;}\n" ++
      "      tags = Text.value_or(topics, \"\")\n" ++
      "      do IO&lt;Api.ArticlePublicationResponse&lt;format&gt;&gt;:\n" ++
      "        article &lt;- sql \"\"\"\n" ++
      "          INSERT INTO articles (slug, author_id, title, description, body, tags)\n" ++
      "          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))\n" ++
      "          RETURNING slug\n" ++
      "        \"\"\"\n" ++
      "        return article_saved(format, article)\n" ++
      "\n" ++
      "def action(context: Controller.SignedIn, format: Accept.Representation, input: Api.ArticleForm) -&gt; IO(Api.ArticlePublicationResponse&lt;format&gt;):\n" ++
      "  publish(Draft.prepare(input), context, format)</code></pre>\n" ++
      "<p>For browsers (<code>Accept.Html{}</code>), <code>article_saved</code> returns <code>Api.ArticlePublication303{Contract.To{Api.target_article(slug)}}</code>. For JSON clients (<code>Accept.Json{}</code>), the exact same controller returns <code>201 Created</code> with <code>{\"slug\": \"...\"}</code>.</p>\n" ++
      "<h3>Enforcing ownership in SQL (<code>routes/editor/_slug/post.bend</code>)</h3>\n" ++
      "<p>Editing an article never regenerates its slug, and enforces authorship directly in the <code>WHERE</code> clause so no separate read-then-check race is possible:</p>\n" ++
      "<pre><code data-language=\"typedsql\">article &lt;- sql \"\"\"\n" ++
      "  UPDATE articles SET title = ${title}, description = ${description}, body = ${body},\n" ++
      "    tags = journal_tags(${tags}), updated_at = now()\n" ++
      "  WHERE slug = ${slug} AND author_id = ${author}\n" ++
      "  RETURNING slug\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>If another signed-in user posts to <code>/editor/{slug}</code>, zero rows match and <code>article_saved</code> returns <code>Api.ArticleWrite404</code>. See <a href=\"/chapitres/autorisation#sql-write\">Authorization</a> and <a href=\"/chapitres/formulaires\">Forms</a>.</p>"}},

    Book.Section{"live", "7. Comments, Markdown &amp; Live Auto Refresh", Html.Trusted{
      "<p>The article page (<code>GET /article/{slug}</code>) combines three BWF features: <code>Action.run</code> for short-circuiting <code>404</code>/<code>500</code> outcomes, client-side Markdown rendering, and PostgreSQL-backed <strong>Auto Refresh</strong> so comments, edits, and favorite counts stream to open tabs without losing unsent form input.</p>\n" ++
      "<h3>Typed refresh filter in <code>routes/article/_slug/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def should_refresh(address: String, article: Sql.Id&lt;\"articles\"&gt;,\n" ++
      "                   articles: Db.change_list(Db.table.Article{}),\n" ++
      "                   comments: Db.change_list(Db.table.ArticleComment{}),\n" ++
      "                   favorites: Db.change_list(Db.table.ArticleFavorite{}),\n" ++
      "                   users: Db.change_list(Db.table.User{}),\n" ++
      "                   follows: Db.change_list(Db.table.Follow{})) -&gt; Bool:\n" ++
      "  match favorites users follows:\n" ++
      "    case Nil{} Nil{} Nil{}:\n" ++
      "      Db.any_change(~Db.table.Article{}, ~String, ~matches_address, address, articles) ||\n" ++
      "        Db.any_change(~Db.table.ArticleComment{}, ~Sql.Id&lt;\"articles\"&gt;, ~comment_matches, article, comments)\n" ++
      "    case _ _ _: True{}\n" ++
      "\n" ++
      "def article_filter(address: String, article: Sql.Id&lt;\"articles\"&gt;) -&gt; Refresh.Filter:\n" ++
      "  Db.watch_lists([Db.table.Article{}, Db.table.ArticleComment{},\n" ++
      "    Db.table.ArticleFavorite{}, Db.table.User{}, Db.table.Follow{}],\n" ++
      "    should_refresh(address, article))\n" ++
      "\n" ++
      "def html(context: Controller.Context, +address: String) -&gt; IO(Api.ArticlePageResponse&lt;Accept.Html{}&gt;):\n" ++
      "  Action.run(Api.ArticlePageResponse&lt;Accept.Html{}&gt;,\n" ++
      "    do Action.Task&lt;Api.ArticlePageResponse&lt;Accept.Html{}&gt;, Api.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;:\n" ++
      "      id : Sql.Id&lt;\"articles\"&gt; &lt;- Api.require_ArticlePage(Accept.Html{}, Sql.Id&lt;\"articles\"&gt;,\n" ++
      "        do IO&lt;Sql.Outcome(Maybe&lt;&amp;2, Sql.Id&lt;\"articles\"&gt;&gt;)&gt;:\n" ++
      "          result &lt;- sql \"\"\"\n" ++
      "            SELECT id FROM articles WHERE slug = ${address} OR legacy_id = ${address} OR id::text = ${address}\n" ++
      "            ORDER BY (slug = ${address}) DESC LIMIT 1\n" ++
      "          \"\"\"\n" ++
      "          return result)\n" ++
      "      Action.Task{do IO&lt;Result&lt;&amp;1, &amp;1, Api.ArticlePageResponse&lt;Accept.Html{}&gt;, Api.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;&gt;:\n" ++
      "        reply : Api.ArticlePageResponse&lt;Accept.Html{}&gt; &lt;- Live.autoRefreshWith(\n" ++
      "          Api.ArticlePageResponse&lt;Accept.Html{}&gt;, article_filter(address, id),\n" ++
      "          Api.ArticlePageUnchanged{}, load(context, Accept.Html{}, address))\n" ++
      "        return Done{reply}})</code></pre>\n" ++
      "<h3>Markdown body and htmx comment form in <code>routes/article/_slug/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">&lt;div class=\"prose prose-neutral dark:prose-invert whitespace-pre-wrap wrap-anywhere\"\n" ++
      "     hx-disable=\"true\" data-markdown=\"true\"&gt;{body}&lt;/div&gt;\n" ++
      "\n" ++
      "&lt;form hx-push-url=\"false\" hx-target=\"this\" hx-swap=\"none\"\n" ++
      "      data-bwf-form-error=\"journal-form-error\" data-bwf-clear-on-204=\"body\"\n" ++
      "      method=\"post\" action={url(\"/article/{slug}/comments\")}&gt;\n" ++
      "  &lt;textarea data-slot=\"textarea\" id=\"article-body\" name=\"body\" rows=\"3\" required&gt;{text}&lt;/textarea&gt;\n" ++
      "  &lt;button data-slot=\"button\" data-variant=\"solid\" type=\"submit\"&gt;Post comment&lt;/button&gt;\n" ++
      "&lt;/form&gt;\n" ++
      "\n" ++
      "&lt;!-- Author delete control using a typed HTTP DELETE route --&gt;\n" ++
      "&lt;button type=\"button\" hx-push-url=\"false\" hx-target=\"this\" hx-swap=\"none\"\n" ++
      "        hx-delete={url(\"/article/{slug}/comments/{comment}\")}&gt;Delete comment&lt;/button&gt;</code></pre>\n" ++
      "<ul>\n" ++
      "<li><code>static/journal.mjs</code> parses elements marked <code>data-markdown=\"true\"</code> with <code>marked</code> and sanitizes the HTML with <code>DOMPurify</code>, re-running on every <code>bwf:refresh</code> event.</li>\n" ++
      "<li>Posting or deleting a comment via htmx returns <code>204 No Content</code>. The attribute <code>data-bwf-clear-on-204=\"body\"</code> clears the sender's textarea while PostgreSQL triggers Auto Refresh to morph the updated comment list into every viewer's page.</li>\n" ++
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
      "<p>Operations marked <code>x-bwf-mcp: true</code> in <code>openapi.yaml</code> (<code>GET /article/{slug}</code>, <code>QUERY /articles</code>, and <code>POST /articles</code>) are automatically compiled into Model Context Protocol tools and mounted by <code>Routes.endpoints()</code> in <code>main.bend</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">Router.dispatch_with_form_theme(\n" ++
      "  ~Config.field_error,\n" ++
      "  body =&gt; default_layout(locale, body),\n" ++
      "  error_views(),\n" ++
      "  Routes.endpoints(),\n" ++
      "  config,\n" ++
      "  request)</code></pre>\n" ++
      "<p>Any MCP client can discover the Journal's tool schemas and call the exact same typed controllers—with the same schema validation and session rules as HTTP callers. Next: read <a href=\"/chapitres/architecture\">Architecture</a> for the full layer map, <a href=\"/chapitres/json\">JSON API &amp; MCP</a> for MCP transport details, or <a href=\"/chapitres/deploiement\">Deployment</a> to ship a standalone binary.</p>"}}
  ]}

def journal_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"journal", Unit{}}, "Votre premier projet",
    "Construisez et explorez l’application Journal (RealWorld) : comptes, articles Markdown, tags, commentaires, Auto Refresh en direct, négociation JSON et outils MCP.", [
    Book.Section{"setup", "1. Démarrer le projet", Html.Trusted{
      "<p>Le dépôt BWF inclut <strong>Journal</strong>, une application complète de publication de type RealWorld dans <code>examples/canonical/</code>. Installez les <a href=\"/fr/chapitres/installation#prerequisites\">prérequis de BWF</a> (Bun, Clang, Node.js 20+, libpq, OpenSSL 3 et les outils serveur PostgreSQL), puis clonez le dépôt et démarrez le serveur de développement :</p>\n" ++
      "<pre><code data-language=\"shell\">git clone https://github.com/vcombey/bwf.git &amp;&amp;\n" ++
      "cd bwf &amp;&amp;\n" ++
      "npm ci &amp;&amp;\n" ++
      "./scripts/bwf dev</code></pre>\n" ++
      "<p>Au premier lancement, <code>./scripts/bwf dev</code> installe la version épinglée du compilateur Bend, initialise un cluster PostgreSQL local dans <code>.bwf/postgres</code>, applique les migrations, compile les assets CSS/JS et démarre le serveur sur <code>http://127.0.0.1:18088</code>.</p>\n" ++
      "<ul>\n" ++
      "<li>Si les binaires serveur PostgreSQL ne sont pas dans <code>PATH</code>, pointez <code>BWF_PG_BIN</code> vers le dossier contenant <code>postgres</code>, <code>initdb</code> et <code>pg_ctl</code> (par exemple <code>export BWF_PG_BIN=\"$(brew --prefix postgresql@18)/bin\"</code>).</li>\n" ++
      "<li>Si le port <code>18088</code> est déjà occupé, lancez <code>BWF_PORT=18089 ./scripts/bwf dev</code>.</li>\n" ++
      "</ul>\n" ++
      "<h3>Structure du projet</h3>\n" ++
      "<p>Tous les chemins mentionnés dans ce tutoriel partent de <code>examples/canonical/</code> :</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Chemin</th><th scope=\"col\">Rôle</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Migrations/007_journal_schema.sql</code></td><td>Tables PostgreSQL, contraintes, index et fonctions SQL utilitaires</td></tr>\n" ++
      "<tr><td><code>openapi.yaml</code></td><td>Routes HTTP, niveaux d’accès, schémas de requêtes/réponses et marqueurs MCP</td></tr>\n" ++
      "<tr><td><code>main.bend</code></td><td>Point d’entrée explicite : layout commun, pages d’erreur, négociation de langue et <code>Router.dispatch_with_form_theme</code></td></tr>\n" ++
      "<tr><td><code>routes/</code></td><td>Un fichier <code>.bend</code> par verbe HTTP (<code>get.bend</code>, <code>post.bend</code>, <code>delete.bend</code>…) mêlant Typed SQL et HTML en ligne, plus des helpers partagés comme <code>routes/Feed.bend</code></td></tr>\n" ++
      "<tr><td><code>Model/</code></td><td>Logique domaine partagée (<code>Draft.prepare</code>, validation, identité du lecteur)</td></tr>\n" ++
      "<tr><td><code>static/</code></td><td>Feuille Tailwind, composants UI et rendu Markdown navigateur (<code>journal.mjs</code>)</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Ouvrez <code>http://127.0.0.1:18088/</code>. Une base neuve affiche un flux vide ; pour tester la recompilation à chaud, modifiez le titre <code>Journal</code> dans <code>routes/get.bend</code>, enregistrez et rechargez la page. Une fois des articles publiés, la page d’accueil les liste avec leurs favoris et les tags populaires :</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/feed.png\" alt=\"Flux d’accueil du Journal affichant les articles publiés, les compteurs de favoris, les onglets Global et Following et la colonne Popular tags\" loading=\"lazy\" />\n" ++
      "  <figcaption>Le flux d’accueil du Journal sur <code>/</code> après la publication de trois articles avec tags et favoris.</figcaption>\n" ++
      "</figure>"}},

    Book.Section{"schema", "2. Concevoir le schéma PostgreSQL", Html.Trusted{
      "<p>BWF fait des migrations PostgreSQL la source de vérité unique du modèle de données. À la compilation, BWF démarre un PostgreSQL éphémère, applique les fichiers de <code>Migrations/</code>, vérifie chaque bloc <code>sql</code> contre le catalogue réel et génère les modules de tables typés dans <code>Bwf.Db</code>.</p>\n" ++
      "<h3>Tables et contraintes principales</h3>\n" ++
      "<p>Dans <code>Migrations/007_journal_schema.sql</code>, les invariants — unicité, clés étrangères, limites de taille et interdiction de se suivre soi-même — sont exprimés directement en SQL :</p>\n" ++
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
      "  updated_at timestamptz NOT NULL DEFAULT now(),\n" ++
      "  legacy_id text UNIQUE\n" ++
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
      "<li>Typed SQL infère les types exacts — dont <code>Sql.Id&lt;\"users\"&gt;</code>, <code>Sql.Id&lt;\"articles\"&gt;</code> et <code>text[]</code> — directement depuis ce DDL. Voir <a href=\"/fr/chapitres/migrations\">Base de données et migrations</a> et <a href=\"/fr/chapitres/relations-sql\">Relations</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"routing", "3. Définir le contrat OpenAPI et les routes", Html.Trusted{
      "<p>Chaque route du Journal est déclarée dans <code>openapi.yaml</code>. Importer <code>./openapi.yaml as Api</code> en Bend génère le routeur, les décodeurs de paramètres et de formulaires, les constructeurs <code>url(...)</code> typés pour HTML et les types de réponse attendus par chaque contrôleur.</p>\n" ++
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
      "            application/json: {schema: {$ref: '#/components/schemas/Article'}}\n" ++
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
      "<p>Chaque chemin et verbe HTTP d’<code>openapi.yaml</code> correspond de façon déterministe à un fichier sous <code>routes/</code> exportant <code>def action(...)</code>, avec <code>_param</code> pour les captures de chemin :</p>\n" ++
      "<pre><code data-language=\"text\">GET    /                                    → routes/get.bend\n" ++
      "GET    /article/{slug}                      → routes/article/_slug/get.bend\n" ++
      "DELETE /article/{slug}                      → routes/article/_slug/delete.bend\n" ++
      "POST   /articles                            → routes/articles/post.bend\n" ++
      "DELETE /article/{slug}/comments/{comment}   → routes/article/_slug/comments/_comment/delete.bend</code></pre>\n" ++
      "<p>Après avoir ajouté des routes dans <code>openapi.yaml</code>, lancez <code>../../scripts/bwf sync</code> depuis <code>examples/canonical/</code> pour générer les fichiers manquants avec leur signature <code>action</code> typée. Dans <code>main.bend</code>, importez <code>./routes as Routes</code> et passez <code>Routes.endpoints()</code> — BWF génère le routeur exhaustif en interne à la compilation et échoue si un fichier manque, est orphelin ou ne correspond pas à la signature :</p>\n" ++
      "<pre><code data-language=\"bend\">import ./routes as Routes\n" ++
      "\n" ++
      "Router.dispatch_with_form_theme(\n" ++
      "  ~Config.field_error,\n" ++
      "  body =&gt; default_layout(locale, body),\n" ++
      "  error_views(),\n" ++
      "  Routes.endpoints(),\n" ++
      "  config,\n" ++
      "  request)</code></pre>\n" ++
      "<p>Comme <code>GET /docs</code> expose le document OpenAPI compilé dans le routeur, la documentation interactive sur <code>http://127.0.0.1:18088/docs</code> reste toujours synchronisée avec le code :</p>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/swagger.png\" alt=\"Interface Swagger UI sur /docs listant les routes OpenAPI 3.2 du Bwf Journal\" loading=\"lazy\" />\n" ++
      "  <figcaption>Swagger UI interactif servi sur <code>/docs</code> directement depuis <code>examples/canonical/openapi.yaml</code>.</figcaption>\n" ++
      "</figure>\n" ++
      "<p>Voir <a href=\"/fr/chapitres/routage\">Routage</a> et <a href=\"/fr/chapitres/controleurs\">Contrôleurs et actions</a> pour la liste complète des extensions <code>x-bwf-*</code>.</p>"}},

    Book.Section{"feed", "4. Construire le flux d’articles", Html.Trusted{
      "<p><code>GET /</code> appelle <code>routes/get.bend</code>. Une seule requête Typed SQL projette les colonnes dans le record généré <code>Api.ArticleView</code> — en calculant les drapeaux <code>following</code> et <code>favorited</code> du lecteur via <code>EXISTS</code> — et lit <code>LIMIT 11</code> lignes pour savoir s’il existe une page suivante sans requête <code>COUNT(*)</code> supplémentaire.</p>\n" ++
      "<h3>Projection Typed SQL dans <code>routes/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"typedsql\">rows &lt;- sql as Api.ArticleView \"\"\"\n" ++
      "  SELECT a.slug AS \"article.slug\", a.title AS \"article.title\",\n" ++
      "    a.description AS \"article.description\", ''::text AS \"article.body\",\n" ++
      "    u.username AS \"article.author.username\",\n" ++
      "    EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id\n" ++
      "            AND f.follower = ${viewer}) AS \"article.author.following\",\n" ++
      "    COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS \"article.tagList\",\n" ++
      "    COALESCE((SELECT count(*) FROM article_favorites f\n" ++
      "              WHERE f.article_id = a.id), 0) AS \"article.favoritesCount\",\n" ++
      "    EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id\n" ++
      "            AND f.user_id = ${viewer}) AS \"article.favorited\",\n" ++
      "    COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,\n" ++
      "    false AS owner\n" ++
      "  FROM articles a JOIN users u ON u.id = a.author_id\n" ++
      "  WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${tag}::text])\n" ++
      "    AND (NOT ${following}::boolean OR EXISTS (\n" ++
      "      SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))\n" ++
      "  ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint\n" ++
      "\"\"\"</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Les alias pointés comme <code>\"article.author.username\"</code> remplissent les champs imbriqués d’<code>Api.ArticleView</code> et sont vérifiés contre PostgreSQL à la compilation.</li>\n" ++
      "<li>Quand <code>${viewer}</code> vaut <code>None{}</code> (visiteur non connecté), PostgreSQL reçoit <code>NULL</code> et les deux expressions <code>EXISTS</code> renvoient <code>false</code>.</li>\n" ++
      "<li>Lors d’une pagination htmx (<code>fragment = True{}</code>), l’action renvoie <code>Api.Feed200Fragment{Feed.list(...)}</code> et évite la requête des tags populaires.</li>\n" ++
      "</ul>\n" ++
      "<h3>Cartes et URLs vérifiées dans <code>routes/Feed.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def article_link(result: Result&lt;&amp;2, &amp;2, String, Api.ArticleSlug&gt;, title: String) -&gt; Html.Html:\n" ++
      "  match result:\n" ++
      "    case Done{slug}: &lt;a href={url(\"/article/{slug}\")}&gt;{title}&lt;/a&gt;\n" ++
      "    case Fail{_}: &lt;span&gt;{title}&lt;/span&gt;\n" ++
      "\n" ++
      "def card(article: Api.ArticleView, signed_in: Bool) -&gt; Html.Html:\n" ++
      "  Api.ArticleView{Api.Article{+slug, title, description, _,\n" ++
      "    Api.ArticleAuthor{username, _}, tags, favorites_count, favorited}, published, _} = article\n" ++
      "  &lt;article class=\"grid gap-2 py-4 wrap-anywhere\"&gt;\n" ++
      "    &lt;header class=\"flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)\"&gt;\n" ++
      "      &lt;div&gt;{author(username)}&lt;small class=\"ms-2\"&gt;{published}&lt;/small&gt;&lt;/div&gt;\n" ++
      "      {favorite_article(Api.make_ArticleSlug(slug),\n" ++
      "        Api.encode_ArticleFavoritesCount(favorites_count), favorited, signed_in)}\n" ++
      "    &lt;/header&gt;\n" ++
      "    &lt;section&gt;\n" ++
      "      &lt;h2 class=\"text-lg font-semibold\"&gt;{article_link(Api.make_ArticleSlug(slug), title)}&lt;/h2&gt;\n" ++
      "      &lt;p&gt;{description}&lt;/p&gt;\n" ++
      "    &lt;/section&gt;\n" ++
      "    &lt;footer class=\"flex flex-wrap gap-2 empty:hidden\"&gt;{tag_links(tags)}&lt;/footer&gt;\n" ++
      "  &lt;/article&gt;\n" ++
      "\n" ++
      "def list(destination: Api.Destination, +rows: List&lt;&amp;2, Api.ArticleView&gt;, signed_in: Bool, page: U32) -&gt; Html.Html:\n" ++
      "  +more = Nat.is_gt(List.length(&amp;2, Api.ArticleView, rows), 10n)\n" ++
      "  &lt;div id=\"article-feed\"&gt;{entries(rows, signed_in)}{pagination(destination, page, more)}&lt;/div&gt;</code></pre>\n" ++
      "<p><code>url(\"/article/{slug}\")</code> est vérifié à la compilation contre <code>openapi.yaml</code> : renommer le chemin ou passer un mauvais type de paramètre déclenche une erreur du compilateur. Voir <a href=\"/fr/chapitres/sql-type\">Typed SQL</a>, <a href=\"/fr/chapitres/vues-html\">Vues et HTML</a> et <a href=\"/fr/chapitres/pagination\">Pagination</a>.</p>"}},

    Book.Section{"accounts", "5. Comptes et validation en ligne", Html.Trusted{
      "<p>Pour tester l’application en direct, créez deux comptes dans deux fenêtres séparées (ou une fenêtre normale et une fenêtre privée) : <code>camille</code> (<code>camille@example.test</code>) et <code>lou</code> (<code>lou@example.test</code>), avec un mot de passe d’au moins 8 caractères. Chaque formulaire <code>POST</code> reçoit automatiquement un jeton CSRF lié à la session.</p>\n" ++
      "<h3>Valider, hacher et connecter (<code>routes/register/post.bend</code>)</h3>\n" ++
      "<pre><code data-language=\"bend\">def registered(result: Sql.Outcome(Maybe&lt;&amp;2, Sql.Id&lt;\"users\"&gt;&gt;), context: Controller.Context) -&gt; IO(Api.RegisterResponse):\n" ++
      "  match result:\n" ++
      "    case Fail{_}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;: return Api.Register500{\"Request failed\"}\n" ++
      "    case Done{Some{Sql.Id{id}}}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        return Api.Register303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}}\n" ++
      "    case Done{None{}}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        return Api.Register409{\"Username or email is already in use\"}\n" ++
      "\n" ++
      "def store_account(result: Result&lt;&amp;1, &amp;1, U32 &amp; String, String&gt;, context: Controller.Context, username: String, email: String) -&gt; IO(Api.RegisterResponse):\n" ++
      "  match result:\n" ++
      "    case Fail{_}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;: return Api.Register500{\"Request failed\"}\n" ++
      "    case Done{hash}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        row &lt;- sql \"\"\"\n" ++
      "          INSERT INTO users (username, email, password_hash)\n" ++
      "          VALUES (${username}, ${email}, ${hash})\n" ++
      "          ON CONFLICT DO NOTHING RETURNING id\n" ++
      "        \"\"\"\n" ++
      "        registered(row, context)\n" ++
      "\n" ++
      "def register_valid(state: Form.State&lt;Api.Registration&gt;, fragment: Bool, context: Controller.Context) -&gt; IO(Api.RegisterResponse):\n" ++
      "  match state:\n" ++
      "    case Form.State{Api.Registration{username, email, password}, Nil{}}:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        hash : Result&lt;&amp;1, &amp;1, U32 &amp; String, String&gt; &lt;- Auth.hash(password)\n" ++
      "        store_account(hash, context, String.trim(username), Validation.normalize_email(email))\n" ++
      "    case invalid:\n" ++
      "      do IO&lt;Api.RegisterResponse&gt;:\n" ++
      "        return rejected(fragment, Register.registration_form(invalid))\n" ++
      "\n" ++
      "def action(context: Controller.Context, fragment: Bool, input: Api.Registration) -&gt; IO(Api.RegisterResponse):\n" ++
      "  Api.Registration{+name, +address, +password} = input\n" ++
      "  errors = List.concat(&amp;2, Form.FieldError&lt;Api.Registration&gt;, [\n" ++
      "    error_when(Validation.valid_username(String.trim(name)), Api.RegistrationFieldUsername{}, \"Enter a valid username\"),\n" ++
      "    error_when(Validation.valid_email(Validation.normalize_email(address)), Api.RegistrationFieldEmail{}, \"Enter a valid email address\"),\n" ++
      "    error_when(Validation.valid_password(password), Api.RegistrationFieldPassword{}, \"Use a password of 8 to 256 characters\")])\n" ++
      "  register_valid(Form.State{Api.Registration{name, address, password}, errors}, fragment, context)</code></pre>\n" ++
      "<h3>Afficher les erreurs de champ dans <code>routes/register/get.bend</code></h3>\n" ++
      "<p><code>Form.render</code> réécrit l’arbre HTML pour attacher <code>aria-invalid</code> et le message d’erreur au champ <code>name=\"...\"</code> correspondant tout en conservant le nom d’utilisateur et l’adresse e-mail saisis :</p>\n" ++
      "<pre><code data-language=\"bend\">def registration_form(state: Form.State&lt;Api.Registration&gt;) -&gt; Html.Html:\n" ++
      "  Form.render(~Api.Registration, state, registration_fields)</code></pre>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/register-error.png\" alt=\"Formulaire d’inscription renvoyant un code 422 avec message d’erreur en ligne sous le champ Password\" loading=\"lazy\" />\n" ++
      "  <figcaption>Réponse <code>422 Unprocessable Content</code> sur <code>POST /register</code> : le nom et l’e-mail restent remplis pendant que <code>Form.render</code> signale l’erreur sous le mot de passe.</figcaption>\n" ++
      "</figure>\n" ++
      "<ul>\n" ++
      "<li><code>Auth.hash(password)</code> hache le mot de passe en <code>scrypt</code> salé avant toute écriture PostgreSQL.</li>\n" ++
      "<li><code>ON CONFLICT DO NOTHING RETURNING id</code> transforme un doublon de nom ou d’e-mail en <code>Done{None{}}</code> et HTTP <code>409</code> sans condition de course.</li>\n" ++
      "<li><code>Contract.SignIn</code> fait tourner le cookie de session dans <code>bwf_sessions</code> et redirige en <code>303 See Other</code>. Voir <a href=\"/fr/chapitres/authentification\">Authentification</a>, <a href=\"/fr/chapitres/validation\">Validation</a> et <a href=\"/fr/chapitres/sessions\">Sessions</a>.</li>\n" ++
      "</ul>"}},

    Book.Section{"articles", "6. Publier et modifier des articles", Html.Trusted{
      "<p>La publication d’un article (<code>POST /articles</code>) et son édition (<code>POST /editor/{slug}</code>) déclarent toutes deux <code>x-bwf-access: signed-in</code> dans <code>openapi.yaml</code>. BWF vérifie la session avant d’appeler le contrôleur et transmet un <code>Controller.SignedIn</code> typé contenant l’identifiant de l’utilisateur connecté.</p>\n" ++
      "<h3>Formulaire d’édition partagé dans <code>routes/editor/get.bend</code></h3>\n" ++
      "<p>Un seul formulaire HTML gère la création et la modification en choisissant l’URL typée d’<code>action</code> selon <code>Maybe&lt;&amp;2, Api.ArticleSlug&gt;</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def form(article: Maybe&lt;&amp;2, Api.ArticleSlug&gt;, title: String, description: String, body: String, tags: String) -&gt; Html.Html:\n" ++
      "  match article:\n" ++
      "    case None{}:\n" ++
      "      &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/articles\")}&gt;\n" ++
      "        {fields(title, description, body, tags)}\n" ++
      "      &lt;/form&gt;\n" ++
      "    case Some{slug}:\n" ++
      "      &lt;form data-bwf-form-error=\"journal-form-error\" method=\"post\" action={url(\"/editor/{slug}\")}&gt;\n" ++
      "        {fields(title, description, body, tags)}\n" ++
      "      &lt;/form&gt;</code></pre>\n" ++
      "<figure class=\"guide-shot\">\n" ++
      "  <img src=\"/static/guide-journal/editor.png\" alt=\"Éditeur d’article du Journal rempli avec un titre, une description, un corps Markdown et des tags\" loading=\"lazy\" />\n" ++
      "  <figcaption>L’éditeur d’article sur <code>/editor</code> rempli avec un brouillon Markdown et des tags séparés par des virgules.</figcaption>\n" ++
      "</figure>\n" ++
      "<h3>Insérer et rediriger avec un type vérifié (<code>routes/articles/post.bend</code>)</h3>\n" ++
      "<pre><code data-language=\"typedsql\">def publish(prepared: Maybe&lt;&amp;2, Api.ArticleForm&gt;, context: Controller.SignedIn, format: Accept.Representation) -&gt; IO(Api.ArticlePublicationResponse&lt;format&gt;):\n" ++
      "  match prepared:\n" ++
      "    case None{}:\n" ++
      "      do IO&lt;Api.ArticlePublicationResponse&lt;format&gt;&gt;:\n" ++
      "        return Api.ArticlePublication422{\"Title, description and body are required and must fit their length limits\"}\n" ++
      "    case Some{Api.ArticleForm{+title, description, body, topics}}:\n" ++
      "      Controller.SignedIn{_, raw_user, _} = context\n" ++
      "      +author = {Sql.Id{raw_user} : Sql.Id&lt;\"users\"&gt;}\n" ++
      "      tags = Text.value_or(topics, \"\")\n" ++
      "      do IO&lt;Api.ArticlePublicationResponse&lt;format&gt;&gt;:\n" ++
      "        article &lt;- sql \"\"\"\n" ++
      "          INSERT INTO articles (slug, author_id, title, description, body, tags)\n" ++
      "          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))\n" ++
      "          RETURNING slug\n" ++
      "        \"\"\"\n" ++
      "        return article_saved(format, article)\n" ++
      "\n" ++
      "def action(context: Controller.SignedIn, format: Accept.Representation, input: Api.ArticleForm) -&gt; IO(Api.ArticlePublicationResponse&lt;format&gt;):\n" ++
      "  publish(Draft.prepare(input), context, format)</code></pre>\n" ++
      "<p>Pour les navigateurs (<code>Accept.Html{}</code>), <code>article_saved</code> renvoie <code>Api.ArticlePublication303{Contract.To{Api.target_article(slug)}}</code>. Pour les clients JSON (<code>Accept.Json{}</code>), le même contrôleur renvoie <code>201 Created</code> avec <code>{\"slug\": \"...\"}</code>.</p>\n" ++
      "<h3>Contrôler la propriété directement en SQL (<code>routes/editor/_slug/post.bend</code>)</h3>\n" ++
      "<p>Modifier un article ne change jamais son slug et vérifie l’auteur directement dans la clause <code>WHERE</code>, sans lecture préalable séparée :</p>\n" ++
      "<pre><code data-language=\"typedsql\">article &lt;- sql \"\"\"\n" ++
      "  UPDATE articles SET title = ${title}, description = ${description}, body = ${body},\n" ++
      "    tags = journal_tags(${tags}), updated_at = now()\n" ++
      "  WHERE slug = ${slug} AND author_id = ${author}\n" ++
      "  RETURNING slug\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Si un autre utilisateur connecté soumet <code>/editor/{slug}</code>, aucune ligne n’est mise à jour et <code>article_saved</code> renvoie <code>Api.ArticleWrite404</code>. Voir <a href=\"/fr/chapitres/autorisation#sql-write\">Autorisation</a> et <a href=\"/fr/chapitres/formulaires\">Formulaires</a>.</p>"}},

    Book.Section{"live", "7. Commentaires, Markdown et Auto Refresh en direct", Html.Trusted{
      "<p>La page article (<code>GET /article/{slug}</code>) combine trois mécanismes BWF : <code>Action.run</code> pour court-circuiter les erreurs <code>404</code>/<code>500</code>, le rendu Markdown dans le navigateur et <strong>Auto Refresh</strong> piloté par PostgreSQL pour synchroniser commentaires, éditions et favoris sans effacer un brouillon en cours de saisie.</p>\n" ++
      "<h3>Filtre de rafraîchissement typé dans <code>routes/article/_slug/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">def should_refresh(address: String, article: Sql.Id&lt;\"articles\"&gt;,\n" ++
      "                   articles: Db.change_list(Db.table.Article{}),\n" ++
      "                   comments: Db.change_list(Db.table.ArticleComment{}),\n" ++
      "                   favorites: Db.change_list(Db.table.ArticleFavorite{}),\n" ++
      "                   users: Db.change_list(Db.table.User{}),\n" ++
      "                   follows: Db.change_list(Db.table.Follow{})) -&gt; Bool:\n" ++
      "  match favorites users follows:\n" ++
      "    case Nil{} Nil{} Nil{}:\n" ++
      "      Db.any_change(~Db.table.Article{}, ~String, ~matches_address, address, articles) ||\n" ++
      "        Db.any_change(~Db.table.ArticleComment{}, ~Sql.Id&lt;\"articles\"&gt;, ~comment_matches, article, comments)\n" ++
      "    case _ _ _: True{}\n" ++
      "\n" ++
      "def article_filter(address: String, article: Sql.Id&lt;\"articles\"&gt;) -&gt; Refresh.Filter:\n" ++
      "  Db.watch_lists([Db.table.Article{}, Db.table.ArticleComment{},\n" ++
      "    Db.table.ArticleFavorite{}, Db.table.User{}, Db.table.Follow{}],\n" ++
      "    should_refresh(address, article))\n" ++
      "\n" ++
      "def html(context: Controller.Context, +address: String) -&gt; IO(Api.ArticlePageResponse&lt;Accept.Html{}&gt;):\n" ++
      "  Action.run(Api.ArticlePageResponse&lt;Accept.Html{}&gt;,\n" ++
      "    do Action.Task&lt;Api.ArticlePageResponse&lt;Accept.Html{}&gt;, Api.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;:\n" ++
      "      id : Sql.Id&lt;\"articles\"&gt; &lt;- Api.require_ArticlePage(Accept.Html{}, Sql.Id&lt;\"articles\"&gt;,\n" ++
      "        do IO&lt;Sql.Outcome(Maybe&lt;&amp;2, Sql.Id&lt;\"articles\"&gt;&gt;)&gt;:\n" ++
      "          result &lt;- sql \"\"\"\n" ++
      "            SELECT id FROM articles WHERE slug = ${address} OR legacy_id = ${address} OR id::text = ${address}\n" ++
      "            ORDER BY (slug = ${address}) DESC LIMIT 1\n" ++
      "          \"\"\"\n" ++
      "          return result)\n" ++
      "      Action.Task{do IO&lt;Result&lt;&amp;1, &amp;1, Api.ArticlePageResponse&lt;Accept.Html{}&gt;, Api.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;&gt;:\n" ++
      "        reply : Api.ArticlePageResponse&lt;Accept.Html{}&gt; &lt;- Live.autoRefreshWith(\n" ++
      "          Api.ArticlePageResponse&lt;Accept.Html{}&gt;, article_filter(address, id),\n" ++
      "          Api.ArticlePageUnchanged{}, load(context, Accept.Html{}, address))\n" ++
      "        return Done{reply}})</code></pre>\n" ++
      "<h3>Corps Markdown et formulaire htmx dans <code>routes/article/_slug/get.bend</code></h3>\n" ++
      "<pre><code data-language=\"bend\">&lt;div class=\"prose prose-neutral dark:prose-invert whitespace-pre-wrap wrap-anywhere\"\n" ++
      "     hx-disable=\"true\" data-markdown=\"true\"&gt;{body}&lt;/div&gt;\n" ++
      "\n" ++
      "&lt;form hx-push-url=\"false\" hx-target=\"this\" hx-swap=\"none\"\n" ++
      "      data-bwf-form-error=\"journal-form-error\" data-bwf-clear-on-204=\"body\"\n" ++
      "      method=\"post\" action={url(\"/article/{slug}/comments\")}&gt;\n" ++
      "  &lt;textarea data-slot=\"textarea\" id=\"article-body\" name=\"body\" rows=\"3\" required&gt;{text}&lt;/textarea&gt;\n" ++
      "  &lt;button data-slot=\"button\" data-variant=\"solid\" type=\"submit\"&gt;Post comment&lt;/button&gt;\n" ++
      "&lt;/form&gt;\n" ++
      "\n" ++
      "&lt;!-- Bouton de suppression auteur sur une route HTTP DELETE typée --&gt;\n" ++
      "&lt;button type=\"button\" hx-push-url=\"false\" hx-target=\"this\" hx-swap=\"none\"\n" ++
      "        hx-delete={url(\"/article/{slug}/comments/{comment}\")}&gt;Delete comment&lt;/button&gt;</code></pre>\n" ++
      "<ul>\n" ++
      "<li><code>static/journal.mjs</code> convertit les blocs <code>data-markdown=\"true\"</code> via <code>marked</code>, nettoie le HTML avec <code>DOMPurify</code> et se relance à chaque événement <code>bwf:refresh</code>.</li>\n" ++
      "<li>Poster ou supprimer un commentaire en htmx renvoie <code>204 No Content</code>. L’attribut <code>data-bwf-clear-on-204=\"body\"</code> vide le champ de l’auteur tandis que PostgreSQL déclenche Auto Refresh pour mettre à jour la liste des commentaires chez tous les lecteurs.</li>\n" ++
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
      "<p>Les opérations marquées <code>x-bwf-mcp: true</code> dans <code>openapi.yaml</code> (<code>GET /article/{slug}</code>, <code>QUERY /articles</code> et <code>POST /articles</code>) sont compilées automatiquement en outils Model Context Protocol et montées par <code>Routes.endpoints()</code> dans <code>main.bend</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">Router.dispatch_with_form_theme(\n" ++
      "  ~Config.field_error,\n" ++
      "  body =&gt; default_layout(locale, body),\n" ++
      "  error_views(),\n" ++
      "  Routes.endpoints(),\n" ++
      "  config,\n" ++
      "  request)</code></pre>\n" ++
      "<p>Tout client MCP découvre les schémas d’outils du Journal et exécute exactement les mêmes contrôleurs typés, avec les mêmes règles de validation et de session qu’en HTTP. Suite : lisez <a href=\"/fr/chapitres/architecture\">Architecture</a> pour la vue d’ensemble, <a href=\"/fr/chapitres/json\">API JSON et MCP</a> pour le transport MCP, ou <a href=\"/fr/chapitres/deploiement\">Déploiement</a> pour livrer un binaire autonome.</p>"}}
  ]}
