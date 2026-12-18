import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def migrations_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"migrations", Unit{}}, "Database & Migrations",
    "Define your PostgreSQL schema in ordered SQL migrations and keep your build-time Typed SQL schema aligned with production.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF treats PostgreSQL SQL as the single source of truth for your database schema. Rather than describing tables in a separate ORM DSL and generating approximate DDL, you write plain, versioned SQL migration files under <code>Migrations/</code>.</p>\n" ++
      "<p>This gives you two immediate advantages:</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Full PostgreSQL expressiveness:</strong> check constraints, partial indexes, <code>GENERATED ALWAYS AS IDENTITY</code>, triggers, SQL functions, and backfills are written directly in SQL with zero abstraction leak.</li>\n" ++
      "<li><strong>One schema for build and runtime:</strong> during <code>bwf check</code> and <code>build</code>, BWF replays these exact migration files into a disposable PostgreSQL instance so <a href=\"/chapitres/sql-type\">Typed SQL</a> and <code>Gen/Types.bend</code> models are checked against the real schema.</li>\n" ++
      "</ul>"}},
    Book.Section{"writing", "Writing Migrations", Html.Trusted{
      "<p>Place numbered <code>.sql</code> files in your application’s <code>Migrations/</code> directory (for example <code>001_accounts.sql</code>, <code>002_articles.sql</code>). BWF executes them in lexicographical order inside a transaction.</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE users (\n" ++
      "  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),\n" ++
      "  username text NOT NULL UNIQUE,\n" ++
      "  email text NOT NULL UNIQUE,\n" ++
      "  password_hash text NOT NULL,\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE articles (\n" ++
      "  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),\n" ++
      "  slug text NOT NULL UNIQUE,\n" ++
      "  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  title text NOT NULL,\n" ++
      "  body text NOT NULL,\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");</code></pre>\n" ++
      "<h3>Evolving an existing schema</h3>\n" ++
      "<p>Never edit a migration file that has already been applied to a shared or production database. Always create a new file with the next sequence number:</p>\n" ++
      "<pre><code data-language=\"sql\">-- Migrations/008_article_notes.sql\n" ++
      "ALTER TABLE articles ADD COLUMN summary text;</code></pre>\n" ++
      "<p>If you add a <code>NOT NULL</code> column or a strict constraint to a populated table, backfill existing rows first inside the migration (or add the column nullable, backfill, then apply <code>SET NOT NULL</code>).</p>"}},
    Book.Section{"running", "Applying Migrations & Ledger", Html.Trusted{
      "<p>In development, <code>bwf dev</code> automatically creates the local PostgreSQL cluster in <code>.bwf/postgres</code> and applies any pending migrations on startup.</p>\n" ++
      "<p>Against an explicit database (staging, production, or a test database), set <code>DATABASE_URL</code> and run:</p>\n" ++
      "<pre><code data-language=\"shell\">bwf migrate</code></pre>\n" ++
      "<p>BWF records every applied file’s name and content checksum in the <code>bwf_migrations</code> ledger table. Running <code>bwf migrate</code> again is idempotent: already-applied files are skipped.</p>\n" ++
      "<p>After applying application migrations, <code>bwf migrate</code> also installs the <code>bwf_table_changed</code> triggers used by <a href=\"/chapitres/auto-refresh\">Auto Refresh</a>.</p>\n" ++
      "<p>Inspect applied migrations with <code>psql</code>:</p>\n" ++
      "<pre><code data-language=\"shell\">psql \"$DATABASE_URL\" -c 'SELECT name FROM bwf_migrations ORDER BY name'</code></pre>"}},
    Book.Section{"fixtures", "Development fixtures", Html.Trusted{
      "<p>Put sample rows in the optional <code>Fixtures.sql</code> at the project root. <code>bwf dev</code> loads them after migrations when it creates the local database. Restarts preserve your edits.</p>\n" ++
      "<pre><code data-language=\"sql\">INSERT INTO users (username, email, password_hash)\n" ++
      "VALUES ('ada', 'ada@example.test', '!');</code></pre>\n" ++
      "<table><thead><tr><th>Command</th><th>Effect</th></tr></thead><tbody>\n" ++
      "<tr><td><code>bwf db check</code></td><td>Check migrations and fixtures in a temporary database.</td></tr>\n" ++
      "<tr><td><code>bwf db reset</code></td><td>Replace all local data with the fixtures.</td></tr>\n" ++
      "<tr><td><code>bwf db reset --no-fixtures</code></td><td>Recreate the local database using only migrations.</td></tr>\n" ++
      "<tr><td><code>bwf db console</code></td><td>Open psql on the development database.</td></tr>\n" ++
      "<tr><td><code>bwf db dump</code></td><td>Replace Fixtures.sql with the local rows after validation.</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Each <code>bwf test</code> run with an isolated database loads the fixtures. <code>bwf check</code>, <code>bwf build</code> and <code>bwf migrate</code> ignore them.</p>\n" ++
      "<p>Add <code>fixtures.exclude=api_keys,oauth_tokens</code> to <code>.bwf-project</code> to skip those tables. Review exports for private data before sharing. BWF already skips sessions and its internal tables.</p>\n"}},
    Book.Section{"generated-models", "Generated Table Models (Gen/Types.bend)", Html.Trusted{
      "<p>From the migrated schema, BWF generates typed table descriptors and row records in <code>Gen/Types.bend</code>. These are used directly by Typed SQL and Auto Refresh filters:</p>\n" ++
      "<ul>\n" ++
      "<li>Table tags such as <code>Gen.table.Article{}</code> and <code>Gen.table.ArticleComment{}</code> for <code>Gen.watch_lists</code>.</li>\n" ++
      "<li>Row records such as <code>Gen.Article</code> with typed field accessors (e.g. <code>Gen.Article.slug(row)</code>, <code>Gen.ArticleComment.article_id(row)</code>).</li>\n" ++
      "<li>Single-column primary and foreign keys share the type of the referenced key, such as <code>Gen.ArticleId</code>.</li>\n" ++
      "</ul><p>Use a schema from <code>Gen/Db.openapi.yaml</code> to share a column with HTTP. The route and the SQL query both use <code>Gen.ArticleCommentId</code>. The HTTP name stays <code>CommentId</code>.</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n  schemas:\n    CommentId:\n      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleCommentId'\n      minimum: 1</code></pre>\n" ++
      "<p>If a component conflicts with a table, rename the component and update its references. Journal uses <code>Gen.Article</code> for the row and <code>Gen.ArticleDetails</code> for the response.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Checksum mismatch on an applied migration</h3>\n" ++
      "<p>BWF compares the checksum stored in <code>bwf_migrations</code> against each file on disk. If an already-applied migration was edited, revert it and put the change in a new numbered file instead.</p>\n" ++
      "<h3>Typed SQL fails to see a new column</h3>\n" ++
      "<p>Verify the file lives in the project’s <code>Migrations/</code> directory with a <code>.sql</code> extension, then run <code>bwf check</code>. BWF rebuilds its compile-time schema from the migration files automatically.</p>"}}
  ]}

def migrations_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"migrations", Unit{}}, "Base de données et migrations",
    "Définir votre schéma PostgreSQL dans des migrations SQL ordonnées et garder le schéma de compilation Typed SQL aligné avec la production.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF utilise le SQL PostgreSQL comme source de vérité unique du schéma. Plutôt que de décrire vos tables dans un DSL d’ORM et de générer un DDL approximatif, vous écrivez des fichiers de migration SQL versionnés dans <code>Migrations/</code>.</p>\n" ++
      "<p>Ce choix apporte deux bénéfices directs :</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Toute la puissance de PostgreSQL :</strong> contraintes <code>CHECK</code>, index partiels, <code>GENERATED ALWAYS AS IDENTITY</code>, fonctions SQL, triggers et backfills s’écrivent directement en SQL, sans couche intermédiaire.</li>\n" ++
      "<li><strong>Un seul schéma pour la compilation et l’exécution :</strong> lors de <code>bwf check</code> et <code>build</code>, BWF rejoue exactement ces migrations dans un PostgreSQL temporaire pour vérifier <a href=\"/fr/chapitres/sql-type\">Typed SQL</a> et générer <code>Gen/Types.bend</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"writing", "Écrire des migrations", Html.Trusted{
      "<p>Placez des fichiers <code>.sql</code> numérotés dans le dossier <code>Migrations/</code> de votre application (par ex. <code>001_accounts.sql</code>, <code>002_articles.sql</code>). BWF les applique dans l’ordre lexicographique, chacun dans une transaction.</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE users (\n" ++
      "  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),\n" ++
      "  username text NOT NULL UNIQUE,\n" ++
      "  email text NOT NULL UNIQUE,\n" ++
      "  password_hash text NOT NULL,\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE articles (\n" ++
      "  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),\n" ++
      "  slug text NOT NULL UNIQUE,\n" ++
      "  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  title text NOT NULL,\n" ++
      "  body text NOT NULL,\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");</code></pre>\n" ++
      "<h3>Faire évoluer un schéma existant</h3>\n" ++
      "<p>Ne modifiez jamais un fichier déjà appliqué sur une base partagée ou en production. Ajoutez toujours un nouveau fichier portant le numéro suivant :</p>\n" ++
      "<pre><code data-language=\"sql\">-- Migrations/008_article_notes.sql\n" ++
      "ALTER TABLE articles ADD COLUMN summary text;</code></pre>\n" ++
      "<p>Si vous ajoutez une colonne <code>NOT NULL</code> ou une contrainte stricte sur une table déjà peuplée, effectuez d’abord le backfill dans la migration avant de poser <code>SET NOT NULL</code>.</p>"}},
    Book.Section{"running", "Appliquer les migrations et consulter le journal", Html.Trusted{
      "<p>En développement, <code>bwf dev</code> crée automatiquement le cluster PostgreSQL local dans <code>.bwf/postgres</code> et applique les migrations en attente au démarrage.</p>\n" ++
      "<p>Sur une base dédiée (staging, production ou base de test), définissez <code>DATABASE_URL</code> et lancez :</p>\n" ++
      "<pre><code data-language=\"shell\">bwf migrate</code></pre>\n" ++
      "<p>BWF enregistre le nom et l’empreinte de chaque fichier appliqué dans la table <code>bwf_migrations</code>. Relancer <code>bwf migrate</code> est idempotent : les fichiers déjà joués sont ignorés.</p>\n" ++
      "<p>Après vos migrations applicatives, <code>bwf migrate</code> installe également les triggers <code>bwf_table_changed</code> utilisés par <a href=\"/fr/chapitres/auto-refresh\">Auto Refresh</a>.</p>\n" ++
      "<p>Inspectez les migrations appliquées avec <code>psql</code> :</p>\n" ++
      "<pre><code data-language=\"shell\">psql \"$DATABASE_URL\" -c 'SELECT name FROM bwf_migrations ORDER BY name'</code></pre>"}},
    Book.Section{"fixtures", "Fixtures de développement", Html.Trusted{
      "<p>Placez vos données d’exemple dans le fichier facultatif <code>Fixtures.sql</code> à la racine du projet. <code>bwf dev</code> les charge après les migrations à la création de la base locale. Les démarrages suivants conservent vos modifications.</p>\n" ++
      "<pre><code data-language=\"sql\">INSERT INTO users (username, email, password_hash)\n" ++
      "VALUES ('ada', 'ada@example.test', '!');</code></pre>\n" ++
      "<table><thead><tr><th>Commande</th><th>Effet</th></tr></thead><tbody>\n" ++
      "<tr><td><code>bwf db check</code></td><td>Vérifie les migrations et les fixtures dans une base temporaire.</td></tr>\n" ++
      "<tr><td><code>bwf db reset</code></td><td>Remplace toutes les données locales par les fixtures.</td></tr>\n" ++
      "<tr><td><code>bwf db reset --no-fixtures</code></td><td>Recrée la base locale avec les migrations seules.</td></tr>\n" ++
      "<tr><td><code>bwf db console</code></td><td>Ouvre psql sur la base de développement.</td></tr>\n" ++
      "<tr><td><code>bwf db dump</code></td><td>Remplace Fixtures.sql par les données locales après vérification.</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Chaque exécution de <code>bwf test</code> avec une base isolée charge les fixtures. <code>bwf check</code>, <code>bwf build</code> et <code>bwf migrate</code> les ignorent.</p>\n" ++
      "<p>Dans <code>.bwf-project</code>, ajoutez <code>fixtures.exclude=api_keys,oauth_tokens</code> pour exclure ces tables. Vérifiez les données privées avant de partager un export. BWF exclut déjà les sessions et ses tables internes.</p>\n"}},
    Book.Section{"generated-models", "Modèles de table générés (Gen/Types.bend)", Html.Trusted{
      "<p>À partir du schéma migré, BWF génère des descripteurs de tables et des records typés dans <code>Gen/Types.bend</code>, directement utilisables par Typed SQL et les filtres Auto Refresh :</p>\n" ++
      "<ul>\n" ++
      "<li>Les étiquettes de tables comme <code>Gen.table.Article{}</code> et <code>Gen.table.ArticleComment{}</code> pour <code>Gen.watch_lists</code>.</li>\n" ++
      "<li>Les records de lignes comme <code>Gen.Article</code> et leurs accesseurs typés (ex. <code>Gen.Article.slug(row)</code>, <code>Gen.ArticleComment.article_id(row)</code>).</li>\n" ++
      "<li>Les clés primaires et étrangères simples partagent le type de la clé référencée, par exemple <code>Gen.ArticleId</code>.</li>\n" ++
      "</ul><p>Une référence à <code>Gen/Db.openapi.yaml</code> permet de partager une colonne avec HTTP. La route et la requête SQL utilisent <code>Gen.ArticleCommentId</code>. Le nom public reste <code>CommentId</code>.</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n  schemas:\n    CommentId:\n      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleCommentId'\n      minimum: 1</code></pre>\n" ++
      "<p>En cas de conflit avec une table, renommez le composant et mettez à jour ses références. Journal utilise <code>Gen.Article</code> pour la ligne et <code>Gen.ArticleDetails</code> pour la réponse.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Empreinte modifiée sur une migration déjà appliquée</h3>\n" ++
      "<p>BWF compare l’empreinte enregistrée dans <code>bwf_migrations</code> au contenu actuel du fichier. Si une migration déjà appliquée a été modifiée, rétablissez-la et placez la correction dans un nouveau fichier numéroté.</p>\n" ++
      "<h3>Typed SQL ne voit pas une nouvelle colonne</h3>\n" ++
      "<p>Vérifiez que le fichier se trouve dans le dossier <code>Migrations/</code> du projet avec l’extension <code>.sql</code>, puis lancez <code>bwf check</code>. BWF reconstruit automatiquement son schéma de compilation depuis les migrations.</p>"}}
  ]}

def routing_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"routage", Unit{}}, "Routing",
    "Declare routes once in OpenAPI so BWF generates the router, parameter decoders, typed URL builders, and controller signatures.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>A route always has two sides that must stay in sync: the server decoding incoming HTTP requests, and the views or redirects building URLs. In BWF, both sides are generated at build time from a single <code>openapi.yaml</code> file.</p>\n" ++
      "<p>Instead of string-based URL formatting that silently breaks after a refactor, renaming a path segment or adding a required parameter makes every broken view link and controller action fail at compile time during <code>bwf check</code>. Meanwhile, the same contract produces interactive Swagger documentation and optional MCP tools.</p>"}},
    Book.Section{"declaring", "Declaring a Route", Html.Trusted{
      "<p>Add paths under <code>paths</code> in <code>openapi.yaml</code>. Every operation must have a unique <code>operationId</code>:</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /healthz:\n" ++
      "    get:\n" ++
      "      operationId: health\n" ++
      "      x-bwf-access: public\n" ++
      "      x-bwf-response-type: Health\n" ++
      "      responses:\n" ++
      "        '200':\n" ++
      "          description: Server ready\n" ++
      "          content:\n" ++
      "            text/plain:\n" ++
      "              schema: { type: string }</code></pre>\n" ++
      "<p>Import the module generated from the application’s OpenAPI contract.</p>\n" ++
      "<pre><code data-language=\"bend\">import ./Gen/Types.bend as Gen</code></pre>\n" ++
      "<p>From <code>operationId: health</code> on <code>GET /healthz</code>, BWF:</p>\n" ++
      "<ul>\n" ++
      "<li>Maps the operation to <code>routes/healthz/get.bend</code> exporting <code>def action(...)</code> (run <code>bwf sync</code> to scaffold it).</li>\n" ++
      "<li>Generates <code>Gen.HealthResponse</code> and <code>Gen.Health200</code> — the typed response variants.</li>\n" ++
      "</ul>\n" ++
      "<p>In any <code>.bend</code> module importing <code>Gen/Types.bend</code>, <code>url(\"/healthz\")</code> is checked against this route at compile time.</p>"}},
    Book.Section{"captures", "Path Captures", Html.Trusted{
      "<p>Bind dynamic URL segments with <code>{name}</code> and declare their schema under <code>parameters</code>:</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /article/{slug}:\n" ++
      "    parameters:\n" ++
      "      - name: slug\n" ++
      "        in: path\n" ++
      "        required: true\n" ++
      "        schema:\n" ++
      "          type: string\n" ++
      "          minLength: 1\n" ++
      "    get:\n" ++
      "      operationId: article\n" ++
      "      x-bwf-access: visitor\n" ++
      "      x-bwf-response-type: ArticlePage\n" ++
      "      responses:\n" ++
      "        '200': { $ref: '#/components/responses/Page' }\n" ++
      "        '404': { $ref: '#/components/responses/404' }</code></pre>\n" ++
      "<p>BWF generates a constrained type (e.g. <code>Gen.ArticleSlug</code>). A direct read of <code>articles.slug</code> already gives you this type in Journal. For raw user input, validate it with <code>Gen.make_ArticleSlug</code> before constructing a link:</p>\n" ++
      "<pre><code data-language=\"bend\">def article_link(raw_slug: String, title: String) -&gt; Html.Html:\n" ++
      "  match Gen.make_ArticleSlug(raw_slug):\n" ++
      "    case Done{slug}: &lt;a href={url(\"/article/{slug}\")}&gt;{title}&lt;/a&gt;\n" ++
      "    case Fail{_}:    &lt;span&gt;{title}&lt;/span&gt;</code></pre>"}},
    Book.Section{"query", "Query Parameters", Html.Trusted{
      "<p>Declare query parameters with <code>in: query</code>. BWF groups all query parameters of an operation into a single generated record (e.g. <code>Gen.HomeQuery</code>):</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /:\n" ++
      "    get:\n" ++
      "      operationId: home\n" ++
      "      parameters:\n" ++
      "        - name: tag\n" ++
      "          in: query\n" ++
      "          schema: { type: string }\n" ++
      "        - name: page\n" ++
      "          in: query\n" ++
      "          schema: { type: integer, minimum: 0 }</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Optional missing parameter → <code>None{}</code>.</li>\n" ++
      "<li>Invalid value or repeated scalar key (<code>?page=1&amp;page=2</code>) → automatic <code>400</code> response before your action runs.</li>\n" ++
      "<li>Array parameters in <code>form</code> style with <code>explode: true</code> (<code>?tag=a&amp;tag=b</code>) decode as an ordered list.</li>\n" ++
      "</ul>"}},
    Book.Section{"urls", "Building URLs", Html.Trusted{
      "<p>In any <code>.bend</code> module that imports your OpenAPI contract, <code>url(\"...\")</code> builds compile-time-checked URLs in both inline HTML attributes and plain Bend expressions:</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;!-- Path capture --&gt;\n" ++
      "&lt;a href={url(\"/article/{slug}\")}&gt;Read article&lt;/a&gt;\n" ++
      "\n" ++
      "&lt;!-- Query shorthand: {page} matches key \"page\"; tag={selected} maps a local variable --&gt;\n" ++
      "&lt;a href={url(\"/?{page}&amp;tag={selected}\")}&gt;Next page&lt;/a&gt;\n" ++
      "\n" ++
      "&lt;!-- POST form: BWF verifies POST exists on this path and checks every form field --&gt;\n" ++
      "&lt;form method=\"post\" action={url(\"/article/{slug}/favorite\")}&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Favorite&lt;/button&gt;\n" ++
      "&lt;/form&gt;\n" ++
      "\n" ++
      "&lt;!-- Typed htmx mutation: BWF verifies DELETE exists on this path and injects CSRF --&gt;\n" ++
      "&lt;button type=\"button\" hx-delete={url(\"/article/{slug}/favorite\")} hx-swap=\"none\"&gt;\n" ++
      "  Remove favorite\n" ++
      "&lt;/button&gt;</code></pre>\n" ++
      "<p>Outside HTML tag attributes—inside helper functions, plain Bend modules, or nested attribute expressions—<code>url(\"...\")</code> resolves <code>GET</code> routes with the exact same compile-time path and query checks:</p>\n" ++
      "<pre><code data-language=\"bend\">def page_url(tag: Maybe&lt;&amp;2, String&gt;, filter: Maybe&lt;&amp;2, Gen.FeedFilter&gt;, page: Maybe&lt;&amp;2, Gen.PageNumber&gt;) -&gt; String:\n" ++
      "  url(\"/?{tag}&amp;feed={filter}&amp;{page}\")</code></pre>\n" ++
      "<p>An optional query variable holding <code>None{}</code> is automatically omitted from the rendered URL. Non-<code>GET</code> mutations use either <code>&lt;form method=\"post\" action={url(\"...\")}&gt;</code> (where BWF also validates form controls) or typed htmx attributes (<code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, <code>hx-delete</code>).</p>"}},
    Book.Section{"precedence", "Static Paths vs Captures", Html.Trusted{
      "<p>A static segment always takes precedence over a capture at the same position. When <code>/articles/new</code> coexists with <code>/articles/{slug}</code>, exclude <code>new</code> in the capture schema so URL builders can never produce an ambiguous link:</p>\n" ++
      "<pre><code data-language=\"yaml\">name: slug\n" ++
      "in: path\n" ++
      "required: true\n" ++
      "schema:\n" ++
      "  type: string\n" ++
      "  not:\n" ++
      "    enum: [new]</code></pre>"}},
    Book.Section{"extensions", "BWF OpenAPI Extensions", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Extension</th><th scope=\"col\">Values</th><th scope=\"col\">Effect</th></tr></thead><tbody>\n" ++
      "<tr><td><code>x-bwf-access</code></td><td><code>public</code>, <code>visitor</code>, <code>session</code>, <code>signed-in</code></td><td>Selects the context type injected into the controller action</td></tr>\n" ++
      "<tr><td><code>x-bwf-response-type</code></td><td>PascalCase name (e.g. <code>Feed</code>)</td><td>Names the response family (<code>Gen.FeedResponse</code>, <code>Gen.Feed200</code>, …)</td></tr>\n" ++
      "<tr><td><code>x-bwf-htmx</code></td><td><code>true</code></td><td>Generate HTML fragments. For live forms, BWF wraps full responses with the page function. Ordinary actions receive a fragment flag.</td></tr>\n" ++
      "<tr><td><code>x-bwf-form-errors</code></td><td><code>true</code></td><td>Collect field errors for a URL-encoded form.</td></tr>\n" ++
      "<tr><td><code>x-bwf-live-validation</code></td><td><code>true</code>, <code>false</code></td><td><a href=\"/chapitres/validation#contract\">Check selected fields on the same POST route</a>. Automatic for POST operations with matching HTML or JSON validation responses for 200 and 422 without extra headers. Set <code>false</code> to keep the ordinary action.</td></tr>\n" ++
      "<tr><td><code>x-bwf-mcp</code></td><td><code>true</code></td><td>Exposes the operation as an MCP tool on <code>/mcp</code> (requires a JSON success response)</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"statuses", "Router HTTP Status Codes", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Status</th><th scope=\"col\">Returned automatically when</th></tr></thead><tbody>\n" ++
      "<tr><td><code>404</code></td><td>No path in <code>openapi.yaml</code> matches the request URL</td></tr>\n" ++
      "<tr><td><code>405</code></td><td>The path matches, but the HTTP method does not (includes <code>Allow</code> header)</td></tr>\n" ++
      "<tr><td><code>400</code></td><td>A path capture or query parameter fails schema decoding, or a scalar query key is repeated</td></tr>\n" ++
      "<tr><td><code>403</code></td><td>A form submission is missing a valid <code>_csrf</code> token</td></tr>\n" ++
      "<tr><td><code>406</code></td><td>The <code>Accept</code> header does not match any declared response media type</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Unknown operation in <code>url(\"...\")</code></h3>\n" ++
      "<p><code>bwf check</code> fails if the path, HTTP method, or parameter name does not match <code>openapi.yaml</code>. Confirm the view imports <code>Gen/Types.bend</code> and check that <code>&lt;form method=\"post\"&gt;</code> targets a declared <code>post</code> operation.</p>\n" ++
      "<h3>Type error passing a <code>String</code> to <code>url(\"/article/{slug}\")</code></h3>\n" ++
      "<p>Constrained path parameters generate a nominal type (like <code>Gen.ArticleSlug</code>). Convert runtime strings with <code>Gen.make_ArticleSlug(raw)</code> and handle <code>Done</code> / <code>Fail</code>.</p>"}}
  ]}

def routing_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"routage", Unit{}}, "Routage",
    "Déclarer vos routes une fois dans OpenAPI pour générer le routeur, les décodeurs, les constructeurs d’URL typés et les signatures des contrôleurs.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Une route a toujours deux faces qui doivent rester synchronisées : le serveur qui décode les requêtes entrantes, et les vues ou redirections qui fabriquent les URL. Dans BWF, les deux sont générés à la compilation depuis un unique fichier <code>openapi.yaml</code>.</p>\n" ++
      "<p>Plutôt que des chaînes d’URL qui cassent silencieusement après un renommage, changer un segment de chemin ou ajouter un paramètre obligatoire fait échouer chaque lien et chaque contrôleur concerné dès <code>bwf check</code>. Ce même contrat sert aussi à publier Swagger UI et, si besoin, des outils MCP.</p>"}},
    Book.Section{"declaring", "Déclarer une route", Html.Trusted{
      "<p>Déclarez vos chemins sous <code>paths</code> dans <code>openapi.yaml</code>. Chaque opération porte un <code>operationId</code> unique :</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /healthz:\n" ++
      "    get:\n" ++
      "      operationId: health\n" ++
      "      x-bwf-access: public\n" ++
      "      x-bwf-response-type: Health\n" ++
      "      responses:\n" ++
      "        '200':\n" ++
      "          description: Serveur disponible\n" ++
      "          content:\n" ++
      "            text/plain:\n" ++
      "              schema: { type: string }</code></pre>\n" ++
      "<p>Importez le module généré à partir du contrat OpenAPI de l’application.</p>\n" ++
      "<pre><code data-language=\"bend\">import ./Gen/Types.bend as Gen</code></pre>\n" ++
      "<p>À partir de <code>operationId: health</code> sur <code>GET /healthz</code>, BWF :</p>\n" ++
      "<ul>\n" ++
      "<li>Associe l’opération au fichier <code>routes/healthz/get.bend</code> exportant <code>def action(...)</code> (lancez <code>bwf sync</code> pour le générer).</li>\n" ++
      "<li>Génère <code>Gen.HealthResponse</code> et <code>Gen.Health200</code> — les variantes de réponse typées.</li>\n" ++
      "</ul>\n" ++
      "<p>Dans tout module <code>.bend</code> qui importe <code>Gen/Types.bend</code>, <code>url(\"/healthz\")</code> est vérifié par rapport à cette route à la compilation.</p>"}},
    Book.Section{"captures", "Paramètres de chemin", Html.Trusted{
      "<p>Déclarez un segment dynamique avec <code>{nom}</code> et son schéma dans <code>parameters</code> :</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /article/{slug}:\n" ++
      "    parameters:\n" ++
      "      - name: slug\n" ++
      "        in: path\n" ++
      "        required: true\n" ++
      "        schema:\n" ++
      "          type: string\n" ++
      "          minLength: 1\n" ++
      "    get:\n" ++
      "      operationId: article\n" ++
      "      x-bwf-access: visitor\n" ++
      "      x-bwf-response-type: ArticlePage\n" ++
      "      responses:\n" ++
      "        '200': { $ref: '#/components/responses/Page' }\n" ++
      "        '404': { $ref: '#/components/responses/404' }</code></pre>\n" ++
      "<p>BWF génère un type contraint (ex. <code>Gen.ArticleSlug</code>). Dans Journal, la lecture directe de <code>articles.slug</code> fournit déjà ce type. Pour une saisie brute, validez-la avec <code>Gen.make_ArticleSlug</code> avant de construire un lien :</p>\n" ++
      "<pre><code data-language=\"bend\">def article_link(raw_slug: String, title: String) -&gt; Html.Html:\n" ++
      "  match Gen.make_ArticleSlug(raw_slug):\n" ++
      "    case Done{slug}: &lt;a href={url(\"/article/{slug}\")}&gt;{title}&lt;/a&gt;\n" ++
      "    case Fail{_}:    &lt;span&gt;{title}&lt;/span&gt;</code></pre>"}},
    Book.Section{"query", "Paramètres de query", Html.Trusted{
      "<p>Déclarez les paramètres <code>in: query</code>. BWF les regroupe dans un record généré (ex. <code>Gen.HomeQuery</code>) :</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /:\n" ++
      "    get:\n" ++
      "      operationId: home\n" ++
      "      parameters:\n" ++
      "        - name: tag\n" ++
      "          in: query\n" ++
      "          schema: { type: string }\n" ++
      "        - name: page\n" ++
      "          in: query\n" ++
      "          schema: { type: integer, minimum: 0 }</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Paramètre facultatif absent → <code>None{}</code>.</li>\n" ++
      "<li>Valeur invalide ou clé scalaire répétée (<code>?page=1&amp;page=2</code>) → réponse <code>400</code> automatique avant l’action.</li>\n" ++
      "<li>Un tableau en style <code>form</code> avec <code>explode: true</code> (<code>?tag=a&amp;tag=b</code>) est décodé en liste ordonnée.</li>\n" ++
      "</ul>"}},
    Book.Section{"urls", "Construire des URL", Html.Trusted{
      "<p>Dans tout module <code>.bend</code> qui importe votre contrat OpenAPI, <code>url(\"...\")</code> construit des URL vérifiées à la compilation aussi bien dans les attributs HTML en ligne que dans les expressions Bend ordinaires :</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;!-- Capture de chemin --&gt;\n" ++
      "&lt;a href={url(\"/article/{slug}\")}&gt;Lire l’article&lt;/a&gt;\n" ++
      "\n" ++
      "&lt;!-- Query : {page} reprend la variable du même nom, tag={selected} associe une autre variable --&gt;\n" ++
      "&lt;a href={url(\"/?{page}&amp;tag={selected}\")}&gt;Page suivante&lt;/a&gt;\n" ++
      "\n" ++
      "&lt;!-- Formulaire POST : BWF vérifie que POST est déclaré sur ce chemin et contrôle chaque champ --&gt;\n" ++
      "&lt;form method=\"post\" action={url(\"/article/{slug}/favorite\")}&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Favori&lt;/button&gt;\n" ++
      "&lt;/form&gt;\n" ++
      "\n" ++
      "&lt;!-- Mutation htmx typée : BWF vérifie que DELETE est déclaré et injecte le CSRF --&gt;\n" ++
      "&lt;button type=\"button\" hx-delete={url(\"/article/{slug}/favorite\")} hx-swap=\"none\"&gt;\n" ++
      "  Retirer des favoris\n" ++
      "&lt;/button&gt;</code></pre>\n" ++
      "<p>Hors attributs de balises HTML — dans des fonctions auxiliaires, des modules Bend ordinaires ou des expressions imbriquées — <code>url(\"...\")</code> résout les routes <code>GET</code> avec les mêmes vérifications de chemin et de query à la compilation :</p>\n" ++
      "<pre><code data-language=\"bend\">def page_url(tag: Maybe&lt;&amp;2, String&gt;, filter: Maybe&lt;&amp;2, Gen.FeedFilter&gt;, page: Maybe&lt;&amp;2, Gen.PageNumber&gt;) -&gt; String:\n" ++
      "  url(\"/?{tag}&amp;feed={filter}&amp;{page}\")</code></pre>\n" ++
      "<p>Une variable facultative à <code>None{}</code> omet automatiquement sa clé dans l’URL. Les mutations hors <code>GET</code> passent par <code>&lt;form method=\"post\" action={url(\"...\")}&gt;</code> (où BWF vérifie aussi les champs du formulaire) ou par les attributs htmx typés (<code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, <code>hx-delete</code>).</p>"}},
    Book.Section{"precedence", "Segments statiques vs captures", Html.Trusted{
      "<p>Un segment statique a toujours priorité sur une capture au même niveau. Si <code>/articles/new</code> coexiste avec <code>/articles/{slug}</code>, excluez <code>new</code> dans le schéma de <code>slug</code> pour empêcher la construction d’une URL ambiguë :</p>\n" ++
      "<pre><code data-language=\"yaml\">name: slug\n" ++
      "in: path\n" ++
      "required: true\n" ++
      "schema:\n" ++
      "  type: string\n" ++
      "  not:\n" ++
      "    enum: [new]</code></pre>"}},
    Book.Section{"extensions", "Extensions OpenAPI BWF", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Extension</th><th scope=\"col\">Valeurs</th><th scope=\"col\">Effet</th></tr></thead><tbody>\n" ++
      "<tr><td><code>x-bwf-access</code></td><td><code>public</code>, <code>visitor</code>, <code>session</code>, <code>signed-in</code></td><td>Choisit le type de contexte injecté au contrôleur</td></tr>\n" ++
      "<tr><td><code>x-bwf-response-type</code></td><td>Nom PascalCase (ex. <code>Feed</code>)</td><td>Nomme la famille de réponses (<code>Gen.FeedResponse</code>, <code>Gen.Feed200</code>…)</td></tr>\n" ++
      "<tr><td><code>x-bwf-htmx</code></td><td><code>true</code></td><td>Génère les fragments HTML. Pour les formulaires interactifs, BWF applique la fonction de page aux réponses complètes. Les actions ordinaires reçoivent un booléen de fragment.</td></tr>\n" ++
      "<tr><td><code>x-bwf-form-errors</code></td><td><code>true</code></td><td>Recueille les erreurs par champ pour un formulaire URL-encodé.</td></tr>\n" ++
      "<tr><td><code>x-bwf-live-validation</code></td><td><code>true</code>, <code>false</code></td><td><a href=\"/fr/chapitres/validation#contract\">Vérifier des champs sur la même route POST</a>. Automatique pour un POST avec réponses de validation 200 et 422 en HTML ou JSON sans en-tête supplémentaire. La valeur <code>false</code> conserve l’action classique.</td></tr>\n" ++
      "<tr><td><code>x-bwf-mcp</code></td><td><code>true</code></td><td>Expose aussi l’opération comme outil MCP sur <code>/mcp</code> (succès JSON requis)</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"statuses", "Codes HTTP gérés par le routeur", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Statut</th><th scope=\"col\">Renvoyé automatiquement lorsque</th></tr></thead><tbody>\n" ++
      "<tr><td><code>404</code></td><td>Aucun chemin de <code>openapi.yaml</code> ne correspond à l’URL</td></tr>\n" ++
      "<tr><td><code>405</code></td><td>Le chemin existe mais pas la méthode HTTP (avec en-tête <code>Allow</code>)</td></tr>\n" ++
      "<tr><td><code>400</code></td><td>Une capture ou une query ne respecte pas le schéma, ou une clé scalaire est répétée</td></tr>\n" ++
      "<tr><td><code>403</code></td><td>Une soumission de formulaire n’a pas de jeton <code>_csrf</code> valide</td></tr>\n" ++
      "<tr><td><code>406</code></td><td>L’en-tête <code>Accept</code> ne correspond à aucun format déclaré</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Opération inconnue dans <code>url(\"...\")</code></h3>\n" ++
      "<p><code>bwf check</code> échoue si le chemin, la méthode ou un paramètre ne correspond pas à <code>openapi.yaml</code>. Vérifiez l’import <code>Gen/Types.bend</code> et que <code>&lt;form method=\"post\"&gt;</code> cible bien une opération <code>post</code>.</p>\n" ++
      "<h3>Erreur de type en passant un <code>String</code> à <code>url(\"/article/{slug}\")</code></h3>\n" ++
      "<p>Les captures contraintes génèrent un type nominal (comme <code>Gen.ArticleSlug</code>). Convertissez les chaînes d’exécution avec <code>Gen.make_ArticleSlug(raw)</code> et traitez <code>Done</code> / <code>Fail</code>.</p>"}}
  ]}

def controllers_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"controleurs", Unit{}}, "Controller & Actions",
    "Implement typed request handlers wired to OpenAPI operations, chain SQL reads with Action.Task, and return pages, fragments, JSON, or redirects.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>Each OpenAPI operation maps to one file under <code>routes/</code>. BWF normally calls <code>action</code>. A POST with validation responses can also export <code>validate</code>. The compiler checks the binding against <code>Gen.Handler(op)</code>.</p>\n" ++
      "<p>This means:</p>\n" ++
      "<ul>\n" ++
      "<li>A public probe only receives <code>Controller.Config</code>, while a protected write receives a verified <code>Controller.SignedIn</code> context and decoded form record.</li>\n" ++
      "<li>An action can only return status codes and payload types declared in its OpenAPI <code>responses</code>.</li>\n" ++
      "<li>Missing route files, orphan verb files, or mismatched action signatures fail compilation immediately — with zero generated binding files in your repository.</li>\n" ++
      "</ul>"}},
    Book.Section{"writing", "Writing an Action", Html.Trusted{
      "<p>Here is the shortest complete route file, <code>routes/healthz/get.bend</code>, implementing <code>GET /healthz</code> (<code>x-bwf-access: public</code>, <code>x-bwf-response-type: Health</code>):</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import ../../Gen/Types.bend as Gen\n" ++
      "import bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++
      "\n" ++
      "def action(config: Controller.Config) -&gt; IO(Gen.HealthResponse):\n" ++
      "  do IO&lt;Gen.HealthResponse&gt;:\n" ++
      "    return Gen.Health200{\"ok\"}</code></pre>\n" ++
      "<p>Because inline HTML and Typed SQL both work inside any <code>.bend</code> file, a page route like <code>routes/article/_slug/get.bend</code> can hold its SQL queries, action handler, and HTML markup together in one file.</p>"}},
    Book.Section{"wiring", "Filesystem Routes and Entry Point", Html.Trusted{
      "<p>Each path and HTTP verb in <code>openapi.yaml</code> maps deterministically to one <code>.bend</code> file under <code>routes/</code>, using <code>_param</code> for path captures:</p>\n" ++
      "<pre><code data-language=\"text\">GET    /                → routes/get.bend\n" ++
      "GET    /healthz         → routes/healthz/get.bend\n" ++
      "GET    /article/{slug}  → routes/article/_slug/get.bend\n" ++
      "DELETE /article/{slug}  → routes/article/_slug/delete.bend\n" ++
      "POST   /articles        → routes/articles/post.bend</code></pre>\n" ++
      "<p>Run <code>bwf sync</code> to create missing actions without changing existing files. In <code>main.bend</code>, call the generated router. It imports the layouts and error pages at build time.</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++
      "import bend-web-framework@0.1.2.0/Http.bend as Http\n" ++
      "import ./Gen/Routes.bend as GenRoutes\n" ++
      "\n" ++
      "def app(config: Controller.Config, request: Http.Request) -&gt; IO(Http.Response):\n" ++
      "  GenRoutes.dispatch(config, request)</code></pre>\n" ++
      "<p>If an action, layout or error page requests a locale, the generated call becomes <code>GenRoutes.dispatch(locale, config, request)</code>. To customize field errors, pass a function of type <code>String -&gt; Html.Html</code> first. Journal lets the router select the locale from <code>Accept-Language</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">GenRoutes.dispatch_localized(~Config.field_error, config, request)</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Each folder can define <a href=\"/chapitres/vues-html#layouts\">a layout and error pages</a> in <code>layout.bend</code>, <code>not_found.bend</code> and <code>error.bend</code>.</li>\n" ++
      "<li>When any operation sets <code>x-bwf-mcp: true</code>, the generated router mounts <code>/mcp</code> ahead of the HTTP routes.</li>\n" ++
      "</ul>"}},
    Book.Section{"access", "Access Contexts (x-bwf-access)", Html.Trusted{
      "<p>The first parameter of an action is determined by <code>x-bwf-access</code> in <code>openapi.yaml</code>:</p>\n" ++
      "<table><thead><tr><th scope=\"col\"><code>x-bwf-access</code></th><th scope=\"col\">First argument</th><th scope=\"col\">Behavior</th></tr></thead><tbody>\n" ++
      "<tr><td><code>public</code></td><td><code>Controller.Config</code></td><td>No session or DB lookup; stays reachable even if PostgreSQL is down</td></tr>\n" ++
      "<tr><td><code>visitor</code></td><td><code>Contract.Visitor</code></td><td>Provides <code>user: Maybe&lt;&amp;2, Sql.Id&lt;&quot;users&quot;&gt;&gt;</code> if a valid session cookie is present; does not create a session</td></tr>\n" ++
      "<tr><td><code>session</code></td><td><code>Controller.Context</code></td><td>Ensures an active session and CSRF token (used for login/register forms)</td></tr>\n" ++
      "<tr><td><code>signed-in</code></td><td><code>Controller.SignedIn</code></td><td>Requires an authenticated user; redirects anonymous requests to <code>login_path</code></td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Extract the authenticated user ID from <code>Controller.SignedIn</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.SignedIn, format: Accept.Representation, input: Gen.ArticleForm) -&gt; Action.Task&lt;Gen.ArticlePublicationResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  # ...</code></pre>"}},
    Book.Section{"task", "Chaining SQL Reads with Action.Task", Html.Trusted{
      "<p>Inside <code>do Action.Task</code>, bind a query directly to use the error responses generated for the operation. This abbreviated HTML handler uses the Journal’s <code>ArticlePage</code> contract.</p>\n" ++
      "<pre><code data-language=\"typedsql\">def heading(value: Gen.ArticleTitle) -&gt; Html.Html:\n" ++
      "  Gen.ArticleTitle{title, _} = value\n" ++
      "  &lt;h1&gt;{title}&lt;/h1&gt;\n" ++
      "\n" ++
      "def headline(slug: Gen.ArticleSlug) -&gt; Action.Task&lt;Gen.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;:\n" ++
      "  do Action.Task:\n" ++
      "    value &lt;- sql \"\"\"SELECT title FROM articles WHERE slug = ${slug} LIMIT 1\"\"\"\n" ++
      "    return Gen.ArticlePage200{heading(value)}</code></pre>\n" ++
      "<p>Import <code>Action.bend</code> as <code>Action</code>. BWF infers the response type from the signature and calls <code>Action.run</code> for the final block. With <code>x-bwf-error-page: true</code> on a 404 or 500, <code>Accept</code> selects the local HTML view, a JSON object with <code>statusCode</code> and <code>message</code>, or plain text.</p>\n" ++
      "<p>With <code>LIMIT 1</code>, a match gives <code>value</code> type <code>Gen.ArticleTitle</code>. Unpack it to display the text. If the query returns no row, BWF uses the operation’s 404. If the contract omits 404, BWF uses its 500. A database failure always uses the 500.</p>\n" ++
      "<ul>\n" ++
      "<li><code>require_*</code> unwraps <code>Some{value}</code> and stops the action on <code>None{}</code> or <code>Fail{_}</code>.</li>\n" ++
      "<li><code>attempt_*</code> takes <code>IO(Sql.Outcome(T))</code>: treats <code>None{}</code> and <code>[]</code> as valid values and returns <code>500</code> on <code>Fail{_}</code>.</li>\n" ++
      "<li>For custom error schemas, call <code>Action.require</code> or <code>Action.attempt</code> directly with your own error responses.</li>\n" ++
      "</ul>"}},
    Book.Section{"redirects", "Redirects & Session Transitions", Html.Trusted{
      "<p>For a <code>303 See Other</code> response, <code>url()</code> checks the destination against a <code>GET</code> route in OpenAPI. Bend checks the types of its path and query parameters.</p>\n" ++
      "<pre><code data-language=\"bend\"># Standard Post/Redirect/Get after creating a resource\n" ++
      "Gen.ArticleWrite303{Contract.To{url(\"/article/{slug}\")}}\n" ++
      "\n" ++
      "# Rotate session + set auth cookie, then redirect home\n" ++
      "Gen.Login303{Contract.SignIn{context, user_id, url(\"/\")}}\n" ++
      "\n" ++
      "# Destroy server session + expire cookie, then redirect home\n" ++
      "Gen.Logout303{Contract.SignOut{context, url(\"/\")}}</code></pre>"}},
    Book.Section{"form", "Bind a live form", Html.Trusted{
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))</code></pre>\n" ++
      "<p>The POST module defines <code>action</code> and optionally <code>validate</code>. Journal keeps its HTML and typed messages in the GET module. See <a href=\"/chapitres/validation#attaching\">Validation</a>.</p>"}},

    Book.Section{"negotiation", "Content Negotiation & htmx Fragments", Html.Trusted{
      "<ul>\n" ++
      "<li><strong>HTML + JSON negotiation:</strong> if an operation declares both <code>text/html</code> and <code>application/json</code>, the action receives <code>format: Accept.Representation</code> (<code>Accept.Html{}</code> or <code>Accept.Json{}</code>) and returns <code>Gen.&lt;Family&gt;Response&lt;format&gt;</code>. BWF automatically adds <code>Vary: Accept</code>.</li>\n" ++
      "<li>For HTML operations, <code>x-bwf-htmx: true</code> adds <code>fragment: Bool</code> to the action. For live forms, BWF chooses the HTML page, fragment or JSON response.</li>\n" ++
      "</ul>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Action signature mismatch in <code>routes/</code></h3>\n" ++
      "<p>Generated action signatures always follow this fixed parameter order (run <code>bwf sync</code> on a new route to scaffold the exact signature):</p>\n" ++
      "<pre><code data-language=\"bend\">(access_context, [format], [fragment], path_captures..., [query], [request_body])</code></pre>\n" ++
      "<h3>Missing or orphan verb file in <code>routes/</code></h3>\n" ++
      "<p>Every verb file (<code>get.bend</code>, <code>post.bend</code>, <code>delete.bend</code>, …) under <code>routes/</code> must match an operation in <code>openapi.yaml</code>. Run <code>bwf sync</code> to scaffold missing routes and list orphan verb files. Keep shared HTML in <code>components/</code>. For example, <code>routes/get.bend</code> imports <code>../components/Feed.bend</code>.</p>\n" ++
      "<h3><code>x-bwf-access: signed-in</code> does not check resource ownership</h3>\n" ++
      "<p><code>Controller.SignedIn</code> proves who the caller is, not what they own. Enforce ownership explicitly in your action or SQL <code>WHERE</code> clause (see <a href=\"/chapitres/autorisation\">Authorization</a>).</p>"}}
  ]}

def controllers_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"controleurs", Unit{}}, "Contrôleurs et actions",
    "Écrire des actions typées reliées à OpenAPI, enchaîner les lectures SQL avec Action.Task et renvoyer pages, fragments, JSON ou redirections.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Chaque opération OpenAPI correspond à un fichier sous <code>routes/</code>. BWF appelle habituellement <code>action</code>. Un POST avec réponses de validation peut aussi exposer <code>validate</code>. Le compilateur vérifie cette liaison avec <code>Gen.Handler(op)</code>.</p>\n" ++
      "<p>Conséquences concrètes :</p>\n" ++
      "<ul>\n" ++
      "<li>Une sonde publique ne reçoit que <code>Controller.Config</code>, tandis qu’une écriture protégée reçoit un contexte <code>Controller.SignedIn</code> vérifié et le formulaire déjà décodé.</li>\n" ++
      "<li>Une action ne peut renvoyer que les statuts et types de corps déclarés dans ses <code>responses</code> OpenAPI.</li>\n" ++
      "<li>Un fichier de route manquant, un fichier verbe orphelin ou une signature incompatible échoue dès la compilation — sans aucun fichier de liaison généré dans votre dépôt.</li>\n" ++
      "</ul>"}},
    Book.Section{"writing", "Écrire une action", Html.Trusted{
      "<p>Voici le fichier de route complet le plus court, <code>routes/healthz/get.bend</code>, pour <code>GET /healthz</code> (<code>x-bwf-access: public</code>, <code>x-bwf-response-type: Health</code>) :</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import ../../Gen/Types.bend as Gen\n" ++
      "import bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++
      "\n" ++
      "def action(config: Controller.Config) -&gt; IO(Gen.HealthResponse):\n" ++
      "  do IO&lt;Gen.HealthResponse&gt;:\n" ++
      "    return Gen.Health200{\"ok\"}</code></pre>\n" ++
      "<p>Comme le HTML en ligne et Typed SQL fonctionnent ensemble dans tout fichier <code>.bend</code>, une route de page comme <code>routes/article/_slug/get.bend</code> réunit ses requêtes SQL, son action et son balisage HTML dans un seul fichier.</p>"}},
    Book.Section{"wiring", "Routes sur le système de fichiers et point d’entrée", Html.Trusted{
      "<p>Chaque chemin et verbe HTTP d’<code>openapi.yaml</code> correspond de façon déterministe à un fichier <code>.bend</code> sous <code>routes/</code>, avec <code>_param</code> pour les captures de chemin :</p>\n" ++
      "<pre><code data-language=\"text\">GET    /                → routes/get.bend\n" ++
      "GET    /healthz         → routes/healthz/get.bend\n" ++
      "GET    /article/{slug}  → routes/article/_slug/get.bend\n" ++
      "DELETE /article/{slug}  → routes/article/_slug/delete.bend\n" ++
      "POST   /articles        → routes/articles/post.bend</code></pre>\n" ++
      "<p>Lancez <code>bwf sync</code> pour créer les actions manquantes sans modifier les fichiers existants. Dans <code>main.bend</code>, appelez le routeur généré. Il importe les layouts et les pages d’erreur à la compilation.</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++
      "import bend-web-framework@0.1.2.0/Http.bend as Http\n" ++
      "import ./Gen/Routes.bend as GenRoutes\n" ++
      "\n" ++
      "def app(config: Controller.Config, request: Http.Request) -&gt; IO(Http.Response):\n" ++
      "  GenRoutes.dispatch(config, request)</code></pre>\n" ++
      "<p>Si une action, un layout ou une page d’erreur demande la locale, l’appel devient <code>GenRoutes.dispatch(locale, config, request)</code>. Pour personnaliser les erreurs de champ, passez en premier une fonction de type <code>String -&gt; Html.Html</code>. Le Journal laisse le routeur choisir la langue à partir de <code>Accept-Language</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">GenRoutes.dispatch_localized(~Config.field_error, config, request)</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Chaque dossier peut définir <a href=\"/fr/chapitres/vues-html#layouts\">un layout et des pages d’erreur</a> dans <code>layout.bend</code>, <code>not_found.bend</code> et <code>error.bend</code>.</li>\n" ++
      "<li>Dès qu’une opération porte <code>x-bwf-mcp: true</code>, le routeur généré monte <code>/mcp</code> avant les routes HTTP.</li>\n" ++
      "</ul>"}},
    Book.Section{"access", "Contextes d’accès (x-bwf-access)", Html.Trusted{
      "<p>Le premier argument d’une action dépend de <code>x-bwf-access</code> dans <code>openapi.yaml</code> :</p>\n" ++
      "<table><thead><tr><th scope=\"col\"><code>x-bwf-access</code></th><th scope=\"col\">Premier argument</th><th scope=\"col\">Comportement</th></tr></thead><tbody>\n" ++
      "<tr><td><code>public</code></td><td><code>Controller.Config</code></td><td>Aucun accès session ni base ; reste joignable même si PostgreSQL est arrêté</td></tr>\n" ++
      "<tr><td><code>visitor</code></td><td><code>Contract.Visitor</code></td><td>Fournit <code>user: Maybe&lt;&amp;2, Sql.Id&lt;&quot;users&quot;&gt;&gt;</code> si un cookie valide est présent, sans créer de session</td></tr>\n" ++
      "<tr><td><code>session</code></td><td><code>Controller.Context</code></td><td>Garantit une session active et un jeton CSRF (formulaires connexion/inscription)</td></tr>\n" ++
      "<tr><td><code>signed-in</code></td><td><code>Controller.SignedIn</code></td><td>Exige un utilisateur connecté ; redirige les anonymes vers <code>login_path</code></td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Extraire l’identifiant utilisateur depuis <code>Controller.SignedIn</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.SignedIn, format: Accept.Representation, input: Gen.ArticleForm) -&gt; Action.Task&lt;Gen.ArticlePublicationResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  # ...</code></pre>"}},
    Book.Section{"task", "Enchaîner des lectures SQL avec Action.Task", Html.Trusted{
      "<p>Dans <code>do Action.Task</code>, liez directement le résultat de la requête pour utiliser les réponses d’erreur générées pour l’opération. Cette version courte de la page HTML utilise le contrat <code>ArticlePage</code> du Journal.</p>\n" ++
      "<pre><code data-language=\"typedsql\">def heading(value: Gen.ArticleTitle) -&gt; Html.Html:\n" ++
      "  Gen.ArticleTitle{title, _} = value\n" ++
      "  &lt;h1&gt;{title}&lt;/h1&gt;\n" ++
      "\n" ++
      "def headline(slug: Gen.ArticleSlug) -&gt; Action.Task&lt;Gen.ArticlePageResponse&lt;Accept.Html{}&gt;&gt;:\n" ++
      "  do Action.Task:\n" ++
      "    value &lt;- sql \"\"\"SELECT title FROM articles WHERE slug = ${slug} LIMIT 1\"\"\"\n" ++
      "    return Gen.ArticlePage200{heading(value)}</code></pre>\n" ++
      "<p>Importez <code>Action.bend</code> avec l’alias <code>Action</code>. BWF déduit le type de réponse de la signature et appelle <code>Action.run</code> pour le dernier bloc. Avec <code>x-bwf-error-page: true</code> sur une 404 ou une 500, <code>Accept</code> sélectionne la vue HTML locale, un objet JSON avec <code>statusCode</code> et <code>message</code>, ou du texte brut.</p>\n" ++
      "<p>Avec <code>LIMIT 1</code>, une ligne donne à <code>value</code> le type <code>Gen.ArticleTitle</code>. Déstructurez cette valeur pour afficher le texte. Si la requête ne renvoie aucune ligne, BWF utilise la 404 de l’opération. Si le contrat ne déclare aucune 404, BWF utilise sa 500. Un échec SQL produit toujours la 500.</p>\n" ++
      "<ul>\n" ++
      "<li><code>require_*</code> extrait la valeur de <code>Some{value}</code> et interrompt l’action sur <code>None{}</code> ou <code>Fail{_}</code>.</li>\n" ++
      "<li><code>attempt_*</code> attend <code>IO(Sql.Outcome(T))</code> : conserve <code>None{}</code> et <code>[]</code> comme succès et renvoie le <code>500</code> sur <code>Fail{_}</code>.</li>\n" ++
      "<li>Pour un schéma d’erreur spécifique, appelez directement <code>Action.require</code> ou <code>Action.attempt</code> avec vos propres réponses typées.</li>\n" ++
      "</ul>"}},
    Book.Section{"redirects", "Redirections et transitions de session", Html.Trusted{
      "<p>Pour une réponse <code>303 See Other</code>, <code>url()</code> vérifie que la destination correspond à une route <code>GET</code> du contrat OpenAPI. Bend vérifie les types des paramètres du chemin et de la requête.</p>\n" ++
      "<pre><code data-language=\"bend\"># Post/Redirect/Get classique après création d’une ressource\n" ++
      "Gen.ArticleWrite303{Contract.To{url(\"/article/{slug}\")}}\n" ++
      "\n" ++
      "# Rotation de session + cookie d’authentification, puis redirection\n" ++
      "Gen.Login303{Contract.SignIn{context, user_id, url(\"/\")}}\n" ++
      "\n" ++
      "# Suppression de la session serveur + expiration du cookie, puis redirection\n" ++
      "Gen.Logout303{Contract.SignOut{context, url(\"/\")}}</code></pre>"}},
    Book.Section{"form", "Relier les fonctions du formulaire", Html.Trusted{
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))</code></pre>\n" ++
      "<p>Le module POST définit <code>action</code> et, si nécessaire, <code>validate</code>. Journal conserve le HTML et les messages typés dans le module GET. Voir <a href=\"/fr/chapitres/validation#attaching\">Validation</a>.</p>"}},

    Book.Section{"negotiation", "Négociation HTML / JSON et fragments htmx", Html.Trusted{
      "<ul>\n" ++
      "<li><strong>Négociation HTML + JSON :</strong> si une opération déclare à la fois <code>text/html</code> et <code>application/json</code>, l’action reçoit <code>format: Accept.Representation</code> (<code>Accept.Html{}</code> ou <code>Accept.Json{}</code>) et renvoie <code>Gen.&lt;Famille&gt;Response&lt;format&gt;</code>. BWF ajoute automatiquement <code>Vary: Accept</code>.</li>\n" ++
      "<li>Sur une opération HTML ordinaire, <code>x-bwf-htmx: true</code> ajoute <code>fragment: Bool</code> à l’action. Sur un formulaire interactif, BWF détermine si la réponse est une page, un fragment ou du JSON.</li>\n" ++
      "</ul>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Erreur de signature dans <code>routes/</code></h3>\n" ++
      "<p>Les signatures d’action suivent toujours cet ordre fixe (lancez <code>bwf sync</code> sur une nouvelle route pour générer la signature exacte) :</p>\n" ++
      "<pre><code data-language=\"bend\">(contexte_acces, [format], [fragment], captures_de_chemin..., [query], [corps])</code></pre>\n" ++
      "<h3>Fichier verbe manquant ou orphelin dans <code>routes/</code></h3>\n" ++
      "<p>Chaque fichier verbe (<code>get.bend</code>, <code>post.bend</code>, <code>delete.bend</code>…) dans <code>routes/</code> doit correspondre à une opération d’<code>openapi.yaml</code>. Lancez <code>bwf sync</code> pour créer les fichiers manquants et repérer les orphelins. Placez le HTML partagé dans <code>components/</code>. Par exemple, <code>routes/get.bend</code> importe <code>../components/Feed.bend</code>.</p>\n" ++
      "<h3><code>x-bwf-access: signed-in</code> ne vérifie pas la propriété</h3>\n" ++
      "<p><code>Controller.SignedIn</code> garantit l’identité de l’appelant, pas ses droits sur la ressource. Vérifiez la propriété dans l’action ou dans la clause SQL <code>WHERE</code> (voir <a href=\"/fr/chapitres/autorisation\">Autorisation</a>).</p>"}}
  ]}
