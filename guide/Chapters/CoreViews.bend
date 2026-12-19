import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def views_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"vues-html", Unit{}}, "Views & HTML",
    "Write type-checked inline HTML directly inside .bend route files and helpers, compose components, customize document heads, and configure layouts and error pages.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF supports inline HTML syntax directly inside ordinary <code>.bend</code> modules — including inside <code>routes/.../&lt;verb&gt;.bend</code> right alongside Typed SQL queries and <code>def action</code>, with no separate template extension.</p>\n" ++
      "<p>During staging, any <code>.bend</code> file importing <code>bend-web-framework@0.1.2.0/Html.bend as Html</code> has its markup lowered into ordinary <code>Html.Html</code> constructors before Bend typechecks the file. Because views are plain Bend functions:</p>\n" ++
      "<ul>\n" ++
      "<li>Component props are normal typed function parameters — forgetting a field or passing the wrong type fails compilation.</li>\n" ++
      "<li>All interpolated <code>{text}</code> expressions are automatically HTML-escaped by <code>Html.render</code>, preventing XSS by default.</li>\n" ++
      "<li>Typed <code>url(\"...\")</code> expressions inside <code>href</code>, <code>action</code>, and <code>hx-*</code> are checked against <code>openapi.yaml</code> at build time.</li>\n" ++
      "</ul>"}},
    Book.Section{"components", "Components & Composition", Html.Trusted{
      "<p>Import <code>bend-web-framework@0.1.2.0/Html.bend as Html</code> and <code>bend-web-framework@0.1.2.0/Text.bend as Text</code> in any <code>.bend</code> file that renders markup. Any function returning <code>Html.Html</code> can be interpolated as a child inside another tag:</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "\n" ++
      "def badge(label: String) -&gt; Html.Html:\n" ++
      "  &lt;span class=\"tag\"&gt;{label}&lt;/span&gt;\n" ++
      "\n" ++
      "def heading(title: String, category: String) -&gt; Html.Html:\n" ++
      "  &lt;header&gt;\n" ++
      "    &lt;h1&gt;{title}&lt;/h1&gt;\n" ++
      "    {badge(category)}\n" ++
      "  &lt;/header&gt;</code></pre>\n" ++
      "<p>Share ordinary markup in a helper module. For registration the GET module owns the form and BWF connects it to the POST using its typed action.</p>\n" ++
      "<h3>Escaping and trusted HTML</h3>\n" ++
      "<p>Interpolating a <code>String</code> like <code>\"&lt;script&gt;\"</code> emits <code>&amp;lt;script&amp;gt;</code>. Only wrap pre-sanitized HTML in <code>Html.Trusted{...}</code> when you deliberately need raw markup.</p>"}},
    Book.Section{"fragments", "Fragments & Lists", Html.Trusted{
      "<p>Use a fragment <code>&lt;&gt;...&lt;/&gt;</code> to return sibling elements without adding an extra wrapper tag to the DOM. Fragments are also the natural return value when recursively rendering a list:</p>\n" ++
      "<pre><code data-language=\"bend\">def tag_list(tags: List&lt;&amp;2, String&gt;) -&gt; Html.Html:\n" ++
      "  match tags:\n" ++
      "    case Nil{}: &lt;&gt;&lt;/&gt;\n" ++
      "    case tag &lt;&gt; rest: &lt;&gt;{badge(tag)}{tag_list(rest)}&lt;/&gt;\n" ++
      "\n" ++
      "def discussion(rows: List&lt;&amp;2, Gen.Comment&gt;) -&gt; Html.Html:\n" ++
      "  match rows:\n" ++
      "    case Nil{}: &lt;p&gt;No comments yet.&lt;/p&gt;\n" ++
      "    case first &lt;&gt; rest: render_comments(first &lt;&gt; rest)</code></pre>\n" ++
      "<div class=\"note\"><p>Check for an empty list <strong>before</strong> entering recursion so the empty-state message does not also render after the last item.</p></div>"}},
    Book.Section{"layouts", "Layouts, &lt;head&gt; Merging & Standalone Pages", Html.Trusted{
      "<p>Write the shared document in <code>routes/layout.bend</code>. The generated router passes the page to <code>layout</code> after the action runs. If no layout provides a document, BWF supplies a basic HTML page.</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "import bend-web-framework@0.1.2.0/Htmx.bend as Htmx\n" ++
      "import bend-web-framework@0.1.2.0/Static.bend as Static\n" ++
      "\n" ++
      "def layout(body: Html.Html) -&gt; Html.Html:\n" ++
      "  &lt;html lang=\"en\" hx-boost=\"true\"&gt;\n" ++
      "    &lt;head&gt;\n" ++
      "      &lt;meta charset=\"utf-8\" /&gt;\n" ++
      "      &lt;meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" /&gt;\n" ++
      "      {@Htmx.assets()}\n" ++
      "      &lt;title&gt;My App&lt;/title&gt;\n" ++
      "      &lt;link rel=\"stylesheet\" href={Static.asset_path(\"site.css\")} /&gt;\n" ++
      "    &lt;/head&gt;\n" ++
      "    &lt;body&gt;&lt;main&gt;{body}&lt;/main&gt;&lt;/body&gt;\n" ++
      "  &lt;/html&gt;</code></pre>\n" ++
      "<h3>Nested layouts</h3>\n" ++
      "<p>In <code>routes/admin/layout.bend</code>, wrap the pages under <code>/admin</code> in a section. BWF places the whole section inside the shared document.</p>\n" ++
      "<pre><code data-language=\"bend\">def layout(body: Html.Html) -&gt; Html.Html:\n" ++
      "  &lt;section&gt;\n" ++
      "    &lt;nav&gt;Administration&lt;/nav&gt;\n" ++
      "    {body}\n" ++
      "  &lt;/section&gt;</code></pre>\n" ++
      "<p>A layout can request the locale, typed path parameters up to its folder and the existing session. For <code>routes/article/_slug/layout.bend</code>, use <code>slug: Gen.ArticleSlug</code> when that is the OpenAPI type. A <code>Controller.SignedIn</code> parameter requires every HTML route below it to use <code>security: [{Session: []}]</code>.</p>\n" ++
      "<p>With boosted links, the browser keeps common layouts while their path parameters stay the same. Changing the slug replaces the article layout. Auto Refresh still requires an explicit subscription.</p>\n" ++
      "<h3>Per-page &lt;title&gt; and &lt;meta&gt; tags</h3>\n" ++
      "<p>Return a root <code>&lt;head&gt;</code> alongside your page content inside a fragment. BWF appends those tags to the layout’s <code>&lt;head&gt;</code>, and the view’s last <code>&lt;title&gt;</code> overrides the layout default:</p>\n" ++
      "<pre><code data-language=\"bend\">def article_page(title: String, description: String, body: String) -&gt; Html.Html:\n" ++
      "  &lt;&gt;\n" ++
      "    &lt;head&gt;\n" ++
      "      &lt;title&gt;{title}&lt;/title&gt;\n" ++
      "      &lt;meta name=\"description\" content={description} /&gt;\n" ++
      "    &lt;/head&gt;\n" ++
      "    &lt;article&gt;&lt;h1&gt;{title}&lt;/h1&gt;&lt;p&gt;{body}&lt;/p&gt;&lt;/article&gt;\n" ++
      "  &lt;/&gt;</code></pre>\n" ++
      "<h3>Bypassing the layout (standalone page)</h3>\n" ++
      "<p>A page or layout with a single <code>&lt;html&gt;</code> root skips all parent layouts. For example, <code>routes/login/layout.bend</code> can provide its own document. Following a link between different document roots loads a new document. To switch roots after a boosted POST, return a 303 redirect. A direct HTML response keeps the current document’s scripts. Fragments, JSON responses and redirects bypass layouts entirely.</p>"}},
    Book.Section{"layout-sql", "SQL in a layout", Html.Trusted{
      "<p>To show the latest title above the page, return the task directly. The router runs it for you. This example uses the Journal’s <code>articles</code> table.</p>\n" ++
      "<pre><code data-language=\"typedsql\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Action.bend as Action\n" ++
      "import bend-web-framework@0.1.2.0/ErrorPage.bend as ErrorPage\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Sql.bend as Sql\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "import ./Gen/Types.bend as Gen\n" ++
      "\n" ++
      "def latest_title(row: Maybe&lt;&amp;2, Gen.ArticleTitle&gt;) -&gt; String:\n" ++
      "  match row:\n" ++
      "    case None{}: \"Journal\"\n" ++
      "    case Some{Gen.ArticleTitle{title, _}}: title\n" ++
      "\n" ++
      "def layout(body: Html.Html) -&gt; Action.Task&lt;ErrorPage.Error, Html.Html&gt;:\n" ++
      "  do Action.Task&lt;ErrorPage.Error, Html.Html&gt;:\n" ++
      "    latest &lt;- sql \"\"\"SELECT title FROM articles ORDER BY created_at DESC, id DESC LIMIT 1\"\"\"\n" ++
      "    title : String = latest_title(latest)\n" ++
      "    return &lt;section&gt;&lt;header&gt;{title}&lt;/header&gt;{body}&lt;/section&gt;</code></pre>\n" ++
      "<p>An empty table gives <code>None{}</code> and displays “Journal”. A SQL failure stops the task, logs the error and triggers a 500. For effects that produce HTML directly, a layout may also return <code>IO(Html.Html)</code>.</p>"}},
    Book.Section{"errors", "Custom Error Pages", Html.Trusted{
      "<p>Define pure functions in <code>routes/admin/not_found.bend</code> and <code>routes/admin/error.bend</code>, respectively. Each file imports <code>Html</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def not_found() -&gt; Html.Html:\n" ++
      "  &lt;h1&gt;Page not found&lt;/h1&gt;</code></pre>\n" ++
      "<pre><code data-language=\"bend\">def error() -&gt; Html.Html:\n" ++
      "  &lt;h1&gt;Service unavailable&lt;/h1&gt;</code></pre>\n" ++
      "<p>For <code>/admin/unknown</code>, BWF looks for a 404 in the closest recognized folder, then its parents. It uses the layouts of the folder that supplies the view. If the admin layout fails, the 500 search starts in its parent to avoid running it again. If the root layout fails, BWF renders the root error view on its own or uses the built-in 500.</p>\n" ++
      "<p>Framework errors follow <code>Accept</code>. A client that prefers JSON gets <code>statusCode</code> and <code>message</code>. If no matching HTML view is available, BWF supplies a default page for HTML clients.</p>\n" ++
      "<h3>Negotiating an action error</h3>\n" ++
      "<p>Add these entries under <code>components.responses</code> and reference them from the operation. BWF checks the three media types and the JSON schema. These 404 and 500 responses accept no custom headers. A failed <code>DELETE</code> can return the local HTML page or the JSON error even when its success response is a 303 redirect.</p>\n" ++
      "<pre><code data-language=\"yaml\">'404':\n" ++
      "  description: Not Found\n" ++
      "  content: &amp;ErrorContent\n" ++
      "    text/html:\n" ++
      "      schema: {type: string}\n" ++
      "    application/json:\n" ++
      "      schema:\n" ++
      "        type: object\n" ++
      "        required: [statusCode, message]\n" ++
      "        properties:\n" ++
      "          statusCode: {type: integer}\n" ++
      "          message: {type: string}\n" ++
      "    text/plain:\n" ++
      "      schema: {type: string}\n" ++
      "'500':\n" ++
      "  description: Internal Server Error\n" ++
      "  content: *ErrorContent</code></pre>\n" ++
      "<h3>Requesting the local 404 from an action</h3>\n" ++
      "<p>For <code>operationId: home</code>, declare an exact 404 with only <code>text/html</code> and no response headers. The generated <code>Gen.Home404Page{}</code> selects the local view. Use <code>Gen.Home404{view}</code> to supply your own content. If the same 404 also offers JSON, use <code>Gen.Home404Page{Unit{}}</code> for HTML and provide the typed payload for JSON. Pass any declared headers as the last argument.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Braces in literal text inside HTML</h3>\n" ++
      "<p>Because <code>{...}</code> starts a Bend expression, wrap literal text containing braces or special characters in a Bend string expression: <code>{\"{\" ++ \"id\" ++ \"}\"}</code>.</p>\n" ++
      "<h3>Missing <code>Text</code> import in a <code>.bend</code> file</h3>\n" ++
      "<p>HTML lowering references <code>Text</code> helpers when interpolating attributes and strings. Keep <code>import bend-web-framework@0.1.2.0/Text.bend as Text</code> at the top of each <code>.bend</code> module.</p>"}}
  ]}

def views_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"vues-html", Unit{}}, "Vues et HTML",
    "Écrire du HTML en ligne vérifié par le compilateur directement dans vos fichiers de route .bend, composer des composants, personnaliser le head et configurer layouts et pages d’erreur.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF prend en charge la syntaxe HTML en ligne directement dans les modules <code>.bend</code> ordinaires — y compris dans <code>routes/.../&lt;verbe&gt;.bend</code> aux côtés des requêtes Typed SQL et de <code>def action</code>, sans extension de gabarit séparée.</p>\n" ++
      "<p>Avant la vérification de types, tout fichier <code>.bend</code> important <code>bend-web-framework@0.1.2.0/Html.bend as Html</code> voit son balisage transformé en constructeurs <code>Html.Html</code> ordinaires. Comme une vue est une simple fonction Bend :</p>\n" ++
      "<ul>\n" ++
      "<li>Les propriétés d’un composant sont des paramètres Bend typés : oublier une donnée ou passer le mauvais type échoue à la compilation.</li>\n" ++
      "<li>Toute expression <code>{texte}</code> interpolée est automatiquement échappée par <code>Html.render</code>, protégeant contre les injections XSS par défaut.</li>\n" ++
      "<li>Les expressions <code>url(\"...\")</code> dans <code>href</code>, <code>action</code> et <code>hx-*</code> sont vérifiées contre <code>openapi.yaml</code> dès le build.</li>\n" ++
      "</ul>"}},
    Book.Section{"components", "Composants et composition", Html.Trusted{
      "<p>Importez <code>bend-web-framework@0.1.2.0/Html.bend as Html</code> et <code>bend-web-framework@0.1.2.0/Text.bend as Text</code> dans tout fichier <code>.bend</code> contenant du HTML en ligne. Toute fonction renvoyant <code>Html.Html</code> s’insère directement comme enfant d’une balise :</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "\n" ++
      "def badge(label: String) -&gt; Html.Html:\n" ++
      "  &lt;span class=\"tag\"&gt;{label}&lt;/span&gt;\n" ++
      "\n" ++
      "def heading(title: String, category: String) -&gt; Html.Html:\n" ++
      "  &lt;header&gt;\n" ++
      "    &lt;h1&gt;{title}&lt;/h1&gt;\n" ++
      "    {badge(category)}\n" ++
      "  &lt;/header&gt;</code></pre>\n" ++
      "<p>Partagez le balisage commun dans un module. Pour l’inscription, le GET contient le formulaire et BWF le relie au POST par son action typée.</p>\n" ++
      "<h3>Échappement et HTML brut</h3>\n" ++
      "<p>Interpoler un <code>String</code> contenant <code>\"&lt;script&gt;\"</code> produit <code>&amp;lt;script&amp;gt;</code>. N’utilisez <code>Html.Trusted{...}</code> que pour du HTML déjà assaini.</p>"}},
    Book.Section{"fragments", "Fragments et listes", Html.Trusted{
      "<p>Un fragment <code>&lt;&gt;...&lt;/&gt;</code> regroupe plusieurs éléments frères sans ajouter de conteneur dans le DOM. C’est aussi la forme naturelle pour parcourir une liste :</p>\n" ++
      "<pre><code data-language=\"bend\">def tag_list(tags: List&lt;&amp;2, String&gt;) -&gt; Html.Html:\n" ++
      "  match tags:\n" ++
      "    case Nil{}: &lt;&gt;&lt;/&gt;\n" ++
      "    case tag &lt;&gt; rest: &lt;&gt;{badge(tag)}{tag_list(rest)}&lt;/&gt;\n" ++
      "\n" ++
      "def discussion(rows: List&lt;&amp;2, Gen.Comment&gt;) -&gt; Html.Html:\n" ++
      "  match rows:\n" ++
      "    case Nil{}: &lt;p&gt;Aucun commentaire pour le moment.&lt;/p&gt;\n" ++
      "    case first &lt;&gt; rest: render_comments(first &lt;&gt; rest)</code></pre>\n" ++
      "<div class=\"note\"><p>Testez la liste vide <strong>avant</strong> d’entrer dans la récursion, sinon le message d’état vide apparaîtra aussi sous le dernier élément.</p></div>"}},
    Book.Section{"layouts", "Layouts, fusion du &lt;head&gt; et pages autonomes", Html.Trusted{
      "<p>Définissez le document commun dans <code>routes/layout.bend</code>. Le routeur généré transmet la page à <code>layout</code> après l’exécution de l’action. Si aucun layout ne fournit de document, BWF crée une page HTML minimale.</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "import bend-web-framework@0.1.2.0/Htmx.bend as Htmx\n" ++
      "import bend-web-framework@0.1.2.0/Static.bend as Static\n" ++
      "\n" ++
      "def layout(body: Html.Html) -&gt; Html.Html:\n" ++
      "  &lt;html lang=\"fr\" hx-boost=\"true\"&gt;\n" ++
      "    &lt;head&gt;\n" ++
      "      &lt;meta charset=\"utf-8\" /&gt;\n" ++
      "      &lt;meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" /&gt;\n" ++
      "      {@Htmx.assets()}\n" ++
      "      &lt;title&gt;Mon application&lt;/title&gt;\n" ++
      "      &lt;link rel=\"stylesheet\" href={Static.asset_path(\"site.css\")} /&gt;\n" ++
      "    &lt;/head&gt;\n" ++
      "    &lt;body&gt;&lt;main&gt;{body}&lt;/main&gt;&lt;/body&gt;\n" ++
      "  &lt;/html&gt;</code></pre>\n" ++
      "<h3>Layouts imbriqués</h3>\n" ++
      "<p>Dans <code>routes/admin/layout.bend</code>, regroupez les pages de <code>/admin</code> dans une section. BWF place cette section dans le document commun.</p>\n" ++
      "<pre><code data-language=\"bend\">def layout(body: Html.Html) -&gt; Html.Html:\n" ++
      "  &lt;section&gt;\n" ++
      "    &lt;nav&gt;Administration&lt;/nav&gt;\n" ++
      "    {body}\n" ++
      "  &lt;/section&gt;</code></pre>\n" ++
      "<p>Un layout peut demander la locale, les paramètres typés du chemin jusqu’à son dossier et la session existante. Dans <code>routes/article/_slug/layout.bend</code>, utilisez <code>slug: Gen.ArticleSlug</code> si OpenAPI déclare ce type. Avec un paramètre <code>Controller.SignedIn</code>, toutes les routes HTML du dossier et de ses sous-dossiers doivent déclarer <code>security: [{Session: []}]</code>.</p>\n" ++
      "<p>Avec les liens boostés, le navigateur conserve les layouts communs tant que leurs paramètres de chemin restent identiques. Changer de slug remplace le layout de l’article. Auto Refresh demande toujours un abonnement explicite.</p>\n" ++
      "<h3>Personnaliser &lt;title&gt; et &lt;meta&gt; par page</h3>\n" ++
      "<p>Placez une balise <code>&lt;head&gt;</code> à la racine de la vue à côté du contenu dans un fragment. BWF ajoute ces balises après celles du layout, et le dernier <code>&lt;title&gt;</code> de la vue remplace le titre par défaut :</p>\n" ++
      "<pre><code data-language=\"bend\">def article_page(title: String, description: String, body: String) -&gt; Html.Html:\n" ++
      "  &lt;&gt;\n" ++
      "    &lt;head&gt;\n" ++
      "      &lt;title&gt;{title}&lt;/title&gt;\n" ++
      "      &lt;meta name=\"description\" content={description} /&gt;\n" ++
      "    &lt;/head&gt;\n" ++
      "    &lt;article&gt;&lt;h1&gt;{title}&lt;/h1&gt;&lt;p&gt;{body}&lt;/p&gt;&lt;/article&gt;\n" ++
      "  &lt;/&gt;</code></pre>\n" ++
      "<h3>Rendre une page autonome sans layout</h3>\n" ++
      "<p>Une page ou un layout avec une unique racine <code>&lt;html&gt;</code> ignore les layouts parents. Ainsi, <code>routes/login/layout.bend</code> peut définir son propre document. Un lien entre deux racines différentes charge un nouveau document. Pour changer de racine après un POST boosté, renvoyez une redirection 303. Une réponse HTML directe conserve les scripts du document courant. Les fragments, les réponses JSON et les redirections évitent tous les layouts.</p>"}},
    Book.Section{"layout-sql", "Lire des données SQL dans un layout", Html.Trusted{
      "<p>Pour afficher le dernier titre au-dessus de la page, renvoyez directement la tâche. Le routeur l’exécute. Cet exemple utilise la table <code>articles</code> du Journal.</p>\n" ++
      "<pre><code data-language=\"typedsql\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Action.bend as Action\n" ++
      "import bend-web-framework@0.1.2.0/ErrorPage.bend as ErrorPage\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Sql.bend as Sql\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "import ./Gen/Types.bend as Gen\n" ++
      "\n" ++
      "def latest_title(row: Maybe&lt;&amp;2, Gen.ArticleTitle&gt;) -&gt; String:\n" ++
      "  match row:\n" ++
      "    case None{}: \"Journal\"\n" ++
      "    case Some{Gen.ArticleTitle{title, _}}: title\n" ++
      "\n" ++
      "def layout(body: Html.Html) -&gt; Action.Task&lt;ErrorPage.Error, Html.Html&gt;:\n" ++
      "  do Action.Task&lt;ErrorPage.Error, Html.Html&gt;:\n" ++
      "    latest &lt;- sql \"\"\"SELECT title FROM articles ORDER BY created_at DESC, id DESC LIMIT 1\"\"\"\n" ++
      "    title : String = latest_title(latest)\n" ++
      "    return &lt;section&gt;&lt;header&gt;{title}&lt;/header&gt;{body}&lt;/section&gt;</code></pre>\n" ++
      "<p>Une table vide donne <code>None{}</code> et affiche « Journal ». Une panne SQL interrompt la tâche. BWF la journalise et déclenche une 500. Un layout peut aussi renvoyer <code>IO(Html.Html)</code> pour des effets qui produisent directement du HTML.</p>"}},
    Book.Section{"errors", "Pages d’erreur personnalisées", Html.Trusted{
      "<p>Définissez ces fonctions pures dans <code>routes/admin/not_found.bend</code> et <code>routes/admin/error.bend</code>, respectivement. Chaque fichier importe <code>Html</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def not_found() -&gt; Html.Html:\n" ++
      "  &lt;h1&gt;Page introuvable&lt;/h1&gt;</code></pre>\n" ++
      "<pre><code data-language=\"bend\">def error() -&gt; Html.Html:\n" ++
      "  &lt;h1&gt;Service indisponible&lt;/h1&gt;</code></pre>\n" ++
      "<p>Pour <code>/admin/unknown</code>, BWF cherche une 404 dans le dossier reconnu le plus proche, puis chez ses parents. La page hérite des layouts du dossier qui fournit la vue. Si le layout d’administration échoue, la recherche de la 500 commence chez son parent pour éviter de le relancer. Si le layout racine échoue, BWF affiche la vue d’erreur racine seule ou sa propre 500.</p>\n" ++
      "<p>Les erreurs du framework respectent <code>Accept</code>. Un client qui préfère JSON reçoit <code>statusCode</code> et <code>message</code>. Si aucune vue HTML ne convient, BWF fournit une page par défaut aux clients HTML.</p>\n" ++
      "<h3>Négocier le format d’une erreur d’action</h3>\n" ++
      "<p>Placez ces entrées sous <code>components.responses</code> et référencez-les dans l’opération. BWF vérifie les trois types de contenu et le schéma JSON. Ces réponses 404 et 500 ne prennent aucun en-tête personnalisé. Un <code>DELETE</code> peut renvoyer la page HTML locale ou l’erreur JSON même si son succès est une redirection 303.</p>\n" ++
      "<pre><code data-language=\"yaml\">'404':\n" ++
      "  description: Not Found\n" ++
      "  content: &amp;ErrorContent\n" ++
      "    text/html:\n" ++
      "      schema: {type: string}\n" ++
      "    application/json:\n" ++
      "      schema:\n" ++
      "        type: object\n" ++
      "        required: [statusCode, message]\n" ++
      "        properties:\n" ++
      "          statusCode: {type: integer}\n" ++
      "          message: {type: string}\n" ++
      "    text/plain:\n" ++
      "      schema: {type: string}\n" ++
      "'500':\n" ++
      "  description: Internal Server Error\n" ++
      "  content: *ErrorContent</code></pre>\n" ++
      "<h3>Demander la 404 locale depuis une action</h3>\n" ++
      "<p>Pour <code>operationId: home</code>, déclarez un statut 404 explicite avec uniquement <code>text/html</code> et sans en-têtes de réponse. Le constructeur généré <code>Gen.Home404Page{}</code> sélectionne la vue locale. Utilisez <code>Gen.Home404{view}</code> pour fournir votre propre contenu. Si la 404 propose aussi JSON, utilisez <code>Gen.Home404Page{Unit{}}</code> pour le HTML et fournissez la valeur typée pour JSON. Passez les éventuels en-têtes déclarés en dernier argument.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Accolades littérales dans du texte HTML</h3>\n" ++
      "<p>Comme <code>{...}</code> ouvre une expression Bend, placez le texte contenant des accolades dans une chaîne Bend : <code>{\"{\" ++ \"id\" ++ \"}\"}</code>.</p>\n" ++
      "<h3>Import <code>Text</code> manquant dans un fichier <code>.bend</code></h3>\n" ++
      "<p>La transformation HTML utilise des helpers du module <code>Text</code>. Conservez <code>import bend-web-framework@0.1.2.0/Text.bend as Text</code> en tête de chaque module <code>.bend</code>.</p>"}}
  ]}

def forms_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"formulaires", Unit{}}, "Forms",
    "Declare HTML form payloads in OpenAPI, receive typed Bend records in controllers, and rely on automatic CSRF token injection and verification.", [
    Book.Section{"introduction", "From OpenAPI to HTML", Html.Trusted{
      "<p>Journal declares the password length once. BWF uses it to render the input and to check direct HTTP requests. The browser can submit the form even when htmx is unavailable.</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;form method=\"post\" action={url(\"/register\")}&gt;\n" ++
      "  &lt;label&gt;Username &lt;input name=\"username\" autocomplete=\"username\" /&gt;&lt;/label&gt;\n" ++
      "  &lt;label&gt;Email &lt;input name=\"email\" type=\"email\" autocomplete=\"email\" /&gt;&lt;/label&gt;\n" ++
      "  &lt;label&gt;Password\n" ++
      "    &lt;input name=\"password\" type=\"password\" autocomplete=\"new-password\" /&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Create account&lt;/button&gt;\n" ++
      "&lt;/form&gt;</code></pre>"}},
    Book.Section{"schema", "Describe the submitted fields", Html.Trusted{
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  schemas:\n" ++
      "    AccountUsername:\n" ++
      "      type: string\n" ++
      "      minLength: 1\n" ++
      "      maxLength: 64\n" ++
      "      not: {type: string, enum: [., ..]}\n" ++
      "    Email: {type: string, format: email, minLength: 1, maxLength: 254}\n" ++
      "    NewPassword:\n" ++
      "      type: string\n" ++
      "      format: password\n" ++
      "      writeOnly: true\n" ++
      "      minLength: 8\n" ++
      "      maxLength: 256\n" ++
      "    Registration:\n" ++
      "      description: Username, email and password for a new account.\n" ++
      "      type: object\n" ++
      "      properties:\n" ++
      "        username: {$ref: '#/components/schemas/AccountUsername'}\n" ++
      "        email: {$ref: '#/components/schemas/Email'}\n" ++
      "        password: {$ref: '#/components/schemas/NewPassword'}\n" ++
      "      additionalProperties: false\n" ++
      "      required: [username, email, password]</code></pre>\n" ++
      "<p>Reference this schema from the POST request body. Every required key must be present. An empty string still counts as present, so set <code>minLength: 1</code> to reject it.</p>\n" ++
      "<pre><code data-language=\"yaml\">requestBody:\n" ++
      "  required: true\n" ++
      "  content:\n" ++
      "    application/x-www-form-urlencoded:\n" ++
      "      schema: {$ref: '#/components/schemas/Registration'}</code></pre>\n" ++
      "<p>BWF checks <code>format: email</code> automatically. The typed form checks the trimmed address and keeps the original input for redisplay. The other checked string formats are <code>uuid</code>, <code>ipv4</code>, <code>date</code>, <code>time</code> and <code>date-time</code>.</p>\n" ++
      "<p>Journal reuses <code>AccountUsername</code>, <code>Email</code> and <code>NewPassword</code> in <code>SettingsForm</code>. Only registration requires a password. In a URL-encoded form, omitting an optional <code>format: password</code> field or sending it once with an empty value gives <code>None{}</code>. Journal keeps the current password. A valid replacement gives <code>Some{secret}</code>. JSON checks an empty string against the schema.</p>\n" ++
      "<p>A scalar accepts one value. An array uses repeated names and preserves order. With <code>additionalProperties: false</code>, BWF checks unknown names too.</p>"}},
    Book.Section{"markup", "Inspect generated controls", Html.Trusted{
      "<h3>Prefill fields with typed values</h3>\n" ++
      "<pre><code data-language=\"bend\">def edit(+title: Gen.ArticleTitle, +body: Gen.ArticleBody) -&gt; Html.Html:\n" ++
      "  &lt;form method=\"post\" action={url(\"/edit\")}&gt;\n" ++
      "    &lt;input name=\"title\" value={title} /&gt;\n" ++
      "    &lt;textarea name=\"body\"&gt;{body}&lt;/textarea&gt;\n" ++
      "  &lt;/form&gt;</code></pre>\n" ++
      "<p>Suppose <code>POST /edit</code> references <code>ArticleTitle</code> and <code>ArticleBody</code> from <code>Gen/Db.openapi.yaml</code>. Swapping the two values fails at build time. So does a raw string in <code>value</code>. For a comment ID field, pass a <code>Gen.ArticleCommentId</code> or handle <code>Gen.decode_ArticleCommentId(\"42\")</code> first. For redisplay after a validation error, <code>Form.value</code> preserves the submitted text. BWF validates it again on submission.</p>\n" ++
      "<pre><code data-language=\"html\">&lt;input name=\"password\" type=\"password\" autocomplete=\"new-password\" required pattern=\"[\\s\\S]{8,256}\" maxlength=\"512\"&gt;</code></pre>\n" ++
      "<p>The pattern counts Unicode code points. HTML <code>maxlength</code> counts UTF-16 units, so BWF allows room for 256 characters that each take two units. The server still rejects 257 code points.</p>\n" ++
      "<p>BSX adds <code>required</code> for a required string with a positive minimum length. Run <code>bwf check</code> to catch misspelled field names, missing controls and conflicting bounds.</p>\n" ++
      "<p>For a GET form, named controls become query parameters. For a POST, BWF checks the action and form view against the OpenAPI contract.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">POST options</th><th scope=\"col\">Controller input</th></tr></thead><tbody>\n" ++
      "<tr><td>Matching 200 and 422 validation responses with a typed HTML view or a JSON-only result schema</td><td><a href=\"/chapitres/validation#contract\">Live validation before the action</a></td></tr>\n" ++
      "<tr><td>Other forms by default</td><td>Decoded record or automatic 422</td></tr>\n" ++
      "<tr><td>Handle field errors inside the action</td><td><code>Form.Submission&lt;Gen.Registration&gt;</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"csrf", "Automatic CSRF Protection", Html.Trusted{
      "<p>You never manually render hidden CSRF inputs in HTML views:</p>\n" ++
      "<ol>\n" ++
      "<li>When rendering a page or fragment for an operation with <code>Controller.Context</code> or <code>Controller.SignedIn</code>, BWF walks the HTML tree and injects <code>&lt;input type=\"hidden\" name=\"_csrf\" value=\"...\" /&gt;</code> into every local <code>POST</code> form, and attaches the CSRF token for typed htmx mutations (<code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, <code>hx-delete</code>).</li>\n" ++
      "<li>When the form or htmx request is submitted, the router verifies that <code>_csrf</code> (or the <code>X-CSRF-Token</code> header) matches the active server-side session before invoking your action.</li>\n" ++
      "<li>If the token is missing or invalid, BWF rejects the request with <code>403 Forbidden</code>.</li>\n" ++
      "</ol>\n" ++
      "<div class=\"note\"><p>Make sure the <code>GET</code> route that renders a login or registration form uses <code>Controller.Context</code> so an anonymous session exists to bind the CSRF token.</p></div>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3><code>403 Forbidden</code> on form submit</h3>\n" ++
      "<p>Inspect the rendered HTML to confirm <code>&lt;input type=\"hidden\" name=\"_csrf\"&gt;</code> is present. If it is missing, check that the <code>GET</code> route rendering the form uses <code>Controller.Context</code> or <code>Controller.SignedIn</code>.</p>\n" ++
      "<h3><code>422 Unprocessable Entity</code> before the controller runs</h3>\n" ++
      "<p>A required property in <code>openapi.yaml</code> is missing from the submitted form or violates schema bounds (such as <code>maxLength</code>). Verify every HTML <code>name</code> matches the OpenAPI property name exactly. For inline validation messages, see <a href=\"/chapitres/validation\">Validation</a>.</p>"}}
  ]}

def forms_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"formulaires", Unit{}}, "Formulaires",
    "Déclarer les formulaires HTML dans OpenAPI, recevoir des records Bend typés dans les contrôleurs et bénéficier de la protection CSRF automatique.", [
    Book.Section{"introduction", "Du contrat OpenAPI au HTML", Html.Trusted{
      "<p>Journal déclare une seule fois la longueur du mot de passe. BWF en déduit les attributs du champ et vérifie aussi les requêtes HTTP directes. Le navigateur peut envoyer le formulaire même sans htmx.</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;form method=\"post\" action={url(\"/register\")}&gt;\n" ++
      "  &lt;label&gt;Username &lt;input name=\"username\" autocomplete=\"username\" /&gt;&lt;/label&gt;\n" ++
      "  &lt;label&gt;Email &lt;input name=\"email\" type=\"email\" autocomplete=\"email\" /&gt;&lt;/label&gt;\n" ++
      "  &lt;label&gt;Password\n" ++
      "    &lt;input name=\"password\" type=\"password\" autocomplete=\"new-password\" /&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Create account&lt;/button&gt;\n" ++
      "&lt;/form&gt;</code></pre>"}},
    Book.Section{"schema", "Décrire les champs envoyés", Html.Trusted{
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  schemas:\n" ++
      "    AccountUsername:\n" ++
      "      type: string\n" ++
      "      minLength: 1\n" ++
      "      maxLength: 64\n" ++
      "      not: {type: string, enum: [., ..]}\n" ++
      "    Email: {type: string, format: email, minLength: 1, maxLength: 254}\n" ++
      "    NewPassword:\n" ++
      "      type: string\n" ++
      "      format: password\n" ++
      "      writeOnly: true\n" ++
      "      minLength: 8\n" ++
      "      maxLength: 256\n" ++
      "    Registration:\n" ++
      "      description: Username, email and password for a new account.\n" ++
      "      type: object\n" ++
      "      properties:\n" ++
      "        username: {$ref: '#/components/schemas/AccountUsername'}\n" ++
      "        email: {$ref: '#/components/schemas/Email'}\n" ++
      "        password: {$ref: '#/components/schemas/NewPassword'}\n" ++
      "      additionalProperties: false\n" ++
      "      required: [username, email, password]</code></pre>\n" ++
      "<p>Référencez ce schéma dans le corps du POST. Chaque clé obligatoire doit être présente. Une chaîne vide compte comme présente. Déclarez <code>minLength: 1</code> pour la refuser.</p>\n" ++
      "<pre><code data-language=\"yaml\">requestBody:\n" ++
      "  required: true\n" ++
      "  content:\n" ++
      "    application/x-www-form-urlencoded:\n" ++
      "      schema: {$ref: '#/components/schemas/Registration'}</code></pre>\n" ++
      "<p>BWF vérifie automatiquement <code>format: email</code>. Le formulaire typé vérifie l’adresse sans les espaces qui l’entourent et conserve la saisie originale pour le réaffichage. Les autres formats de chaîne vérifiés sont <code>uuid</code>, <code>ipv4</code>, <code>date</code>, <code>time</code> et <code>date-time</code>.</p>\n" ++
      "<p>Journal réutilise <code>AccountUsername</code>, <code>Email</code> et <code>NewPassword</code> dans <code>SettingsForm</code>. Seule l’inscription exige le mot de passe. Dans un formulaire URL-encodé, un champ facultatif de format <code>password</code> absent ou envoyé une seule fois à vide donne <code>None{}</code>. Journal conserve alors le mot de passe actuel. Une nouvelle valeur valide donne <code>Some{secret}</code>. En JSON, le schéma s’applique aussi à la chaîne vide.</p>\n" ++
      "<p>Un scalaire accepte une seule valeur. Un tableau accepte plusieurs occurrences du même nom et conserve leur ordre. Avec <code>additionalProperties: false</code>, BWF vérifie aussi les noms inconnus.</p>"}},
    Book.Section{"markup", "Inspecter les contrôles générés", Html.Trusted{
      "<h3>Préremplir les champs avec des valeurs typées</h3>\n" ++
      "<pre><code data-language=\"bend\">def edit(+title: Gen.ArticleTitle, +body: Gen.ArticleBody) -&gt; Html.Html:\n" ++
      "  &lt;form method=\"post\" action={url(\"/edit\")}&gt;\n" ++
      "    &lt;input name=\"title\" value={title} /&gt;\n" ++
      "    &lt;textarea name=\"body\"&gt;{body}&lt;/textarea&gt;\n" ++
      "  &lt;/form&gt;</code></pre>\n" ++
      "<p>Supposons que <code>POST /edit</code> référence <code>ArticleTitle</code> et <code>ArticleBody</code> dans <code>Gen/Db.openapi.yaml</code>. Inverser les deux valeurs ou passer une chaîne brute dans <code>value</code> échoue à la compilation. Pour un identifiant de commentaire, passez un <code>Gen.ArticleCommentId</code> ou traitez d’abord le résultat de <code>Gen.decode_ArticleCommentId(\"42\")</code>. Après une erreur de validation, <code>Form.value</code> conserve le texte saisi pour le réafficher. BWF le valide à nouveau à l’envoi.</p>\n" ++
      "<pre><code data-language=\"html\">&lt;input name=\"password\" type=\"password\" autocomplete=\"new-password\" required pattern=\"[\\s\\S]{8,256}\" maxlength=\"512\"&gt;</code></pre>\n" ++
      "<p>Le motif compte les points de code Unicode. L’attribut HTML <code>maxlength</code> compte les unités UTF-16. BWF laisse donc la place à 256 caractères de deux unités chacun. Le serveur refuse toujours 257 points de code.</p>\n" ++
      "<p>BSX ajoute <code>required</code> à une chaîne obligatoire de longueur minimale positive. Lancez <code>bwf check</code> pour repérer les noms incorrects, les contrôles manquants et les bornes contradictoires.</p>\n" ++
      "<p>Pour un formulaire GET, les contrôles nommés deviennent des paramètres de requête. Pour un POST, BWF vérifie l’action et la vue du formulaire à partir du contrat OpenAPI.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Options du POST</th><th scope=\"col\">Entrée du contrôleur</th></tr></thead><tbody>\n" ++
      "<tr><td>Réponses de validation 200 et 422 compatibles avec une vue HTML typée ou un schéma de résultat exclusivement JSON</td><td><a href=\"/fr/chapitres/validation#contract\">Validation en cours de saisie avant l’action</a></td></tr>\n" ++
      "<tr><td>Autres formulaires par défaut</td><td>Enregistrement décodé ou réponse 422 automatique</td></tr>\n" ++
      "<tr><td>Traiter les erreurs par champ dans l’action</td><td><code>Form.Submission&lt;Gen.Registration&gt;</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"csrf", "Protection CSRF automatique", Html.Trusted{
      "<p>Vous n’avez jamais à écrire le champ caché CSRF à la main dans vos vues HTML :</p>\n" ++
      "<ol>\n" ++
      "<li>Lors du rendu d’une page ou d’un fragment pour une route <code>Controller.Context</code> ou <code>Controller.SignedIn</code>, BWF parcourt l’arbre HTML, insère <code>&lt;input type=\"hidden\" name=\"_csrf\" value=\"...\" /&gt;</code> dans chaque formulaire <code>POST</code> local et transmet le jeton CSRF aux mutations htmx typées (<code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, <code>hx-delete</code>).</li>\n" ++
      "<li>À la soumission du formulaire ou de la requête htmx, le routeur vérifie que <code>_csrf</code> (ou l’en-tête <code>X-CSRF-Token</code>) correspond à la session serveur active avant d’appeler votre action.</li>\n" ++
      "<li>Si le jeton manque ou ne correspond pas, BWF renvoie <code>403 Forbidden</code>.</li>\n" ++
      "</ol>\n" ++
      "<div class=\"note\"><p>Veillez à ce que la route <code>GET</code> qui affiche un formulaire de connexion ou d’inscription déclare <code>Controller.Context</code> pour qu’une session anonyme existe afin de lier le jeton CSRF.</p></div>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3><code>403 Forbidden</code> lors de la soumission</h3>\n" ++
      "<p>Inspectez le HTML rendu pour vérifier la présence de <code>&lt;input type=\"hidden\" name=\"_csrf\"&gt;</code>. S’il est absent, vérifiez que le <code>GET</code> qui affiche le formulaire utilise bien <code>Controller.Context</code> ou <code>Controller.SignedIn</code>.</p>\n" ++
      "<h3><code>422 Unprocessable Entity</code> avant l’exécution du contrôleur</h3>\n" ++
      "<p>Un champ requis dans <code>openapi.yaml</code> manque ou dépasse les bornes du schéma (ex. <code>maxLength</code>). Vérifiez que chaque attribut <code>name</code> correspond exactement au schéma. Pour afficher des messages par champ, consultez <a href=\"/fr/chapitres/validation\">Validation</a>.</p>"}}
  ]}

def validation_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"validation", Unit{}}, "Validation",
    "Check a field, a group or the entire form on the same POST route. Return translated HTML while the user types and run the same checks before saving.", [
    Book.Section{"introduction", "How Journal checks a registration", Html.Trusted{
      "<p>When you type a username, htmx sends that field to <code>POST /register</code>. Journal checks its length, then queries the database. The same POST handles JSON and the final submission.</p>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))</code></pre>\n" ++
      "<table class=\"validation-lifecycle\"><thead><tr><th scope=\"col\">Function</th><th scope=\"col\">When BWF calls it</th><th scope=\"col\">Result</th></tr></thead><tbody>\n" ++
      "<tr><td><code>validate</code></td><td>After decoding the selected fields</td><td>Checked values or typed errors</td></tr>\n" ++
      "<tr><td>Response</td><td>Every preview, including errors</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td>Response</td><td>Invalid submission</td><td>422 · HTML / JSON</td></tr>\n" ++
      "<tr><td><code>action</code></td><td>Valid submission</td><td>303 on creation, 422 on conflict</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"contract", "Live validation on POST /register", Html.Trusted{
      "<p>For HTML, give the GET action a typed form parameter such as <code>Gen.RegisterView&lt;Account.BusinessError&gt;</code> or provide a typed HTML renderer in the POST module. An existing POST without a form view stays ordinary even if it returns 200 and 422. It rejects <code>BWF-Validate</code> before calling the action. JSON-only validation uses the result schema.</p>\n" ++
      "<p>Declare the same schema for both request bodies. For 200 and 422, declare HTML, JSON or both. The JSON object contains <code>valid</code> and an <code>errors</code> array. Each item has <code>field</code>, <code>code</code> and <code>message</code>.</p>\n" ++
      "<p>For <code>POST /articles</code>, Journal declares a JSON array for the 422 response. The client receives the field errors directly. A preview still returns <code>{valid, errors}</code> with status 200. A successful submission returns the slug with status 201.</p>\n" ++
      "<pre><code data-language=\"yaml\">requestBody:\n  required: true\n  content:\n    application/x-www-form-urlencoded:\n      schema: {$ref: '#/components/schemas/Registration'}\n    application/json:\n      schema: {$ref: '#/components/schemas/Registration'}</code></pre>\n" ++
      "<p>Place this group inside the form. BSX derives <code>hx-params=\"username\"</code>. Keep the target in the HTML even when the message is empty.</p>\n" ++
      "<pre><code data-language=\"html\">&lt;ui-field&gt;\n" ++
      "  &lt;ui-field-label&gt;Username&lt;/ui-field-label&gt;\n" ++
      "  &lt;ui-input&gt;\n" ++
      "    &lt;input name=\"username\"\n" ++
      "      aria-describedby=\"username-feedback\" hx-post={url(\"/register\")}\n" ++
      "      hx-trigger=\"input changed delay:400ms\" hx-sync=\"this:replace\"\n" ++
      "      hx-headers='{\"BWF-Validate\":\"username\"}'\n" ++
      "      hx-select=\"#username-feedback\" hx-target=\"#username-feedback\"\n" ++
      "      hx-swap=\"outerHTML\" /&gt;\n" ++
      "  &lt;/ui-input&gt;\n" ++
      "  &lt;div id=\"username-feedback\" aria-live=\"polite\"&gt;\n" ++
      "    {username_feedback(locale,username)}\n" ++
      "  &lt;/div&gt;\n" ++
      "&lt;/ui-field&gt;</code></pre>\n" ++
      "<p>Use <code>username,email</code> for a group or <code>*</code> for the whole form, including secrets. Keep the header intact. An absent header requests final submission.</p>"}},
    Book.Section{"requests", "Choose which fields to send", Html.Trusted{
      "<table><thead><tr><th scope=\"col\"><code>BWF-Validate</code></th><th scope=\"col\">Fields</th><th scope=\"col\">Response</th></tr></thead><tbody>\n" ++
      "<tr><td><code>username</code></td><td>Username only</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td><code>username,email</code></td><td>Both, without password</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td><code>*</code></td><td>All, including secrets</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td>Absent</td><td>All</td><td>422 · HTML / JSON or <code>action</code> on success</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Preserve the header through any proxy. Removing it turns a full preview into a submission. See <a href=\"/chapitres/htmx#validation\">Group validation with htmx</a>.</p>"}},
    Book.Section{"generated", "Generated types and proofs", Html.Trusted{
      "<p>The <code>NewPassword</code> schema in <a href=\"/chapitres/formulaires#schema\">Forms</a> sets the length to 8–256 code points. BWF generates a constructor that returns a result and a type carrying the proof.</p>\n" ++
      "<pre><code data-language=\"bend\">def valid_NewPassword(+value: String) -&gt; Bool:\n" ++
      "  Nat.is_ge(String.length(value), 8n) &amp;&amp; Nat.is_le(String.length(value), 256n)\n" ++
      "\n" ++
      "type NewPassword is Data:\n" ++
      "  NewPassword{value: String, -proof: Url.Proof(valid_NewPassword(value))}\n" ++
      "\n" ++
      "type NewPasswordError is Data:\n" ++
      "  NewPasswordTooShort{minimum: Nat}\n" ++
      "  NewPasswordTooLong{maximum: Nat}\n" ++
      "\n" ++
      "def refine_NewPassword(+value: String) -&gt; Result&lt;&amp;2,&amp;2,NewPasswordError,NewPassword&gt;:\n" ++
      "  do Result&lt;&amp;2,&amp;2,NewPasswordError,NewPassword&gt;:\n" ++
      "    proof : Url.Proof(valid_NewPassword(value)) &lt;- prove_NewPassword(Nat.is_ge(String.length(value), 8n), Nat.is_le(String.length(value), 256n))\n" ++
      "    return NewPassword{value,proof}</code></pre>\n" ++
      "<p><code>Gen.refine_NewPassword(raw)</code> returns the typed failure or the value with its proof. <code>Gen.make_NewPassword</code> keeps the string error for existing callers. Validate a transformed value again.</p>\n" ++
      "<pre><code data-language=\"bend\">type RegisterInput is Data:\n" ++
      "  RegisterInput{username: Form.Checked&lt;AccountUsername, AccountUsernameError&gt;,\n" ++
      "    email: Form.Checked&lt;Email, EmailError&gt;,\n" ++
      "    password: Form.Checked&lt;NewPassword, NewPasswordError&gt;}\n" ++
      "\n" ++
      "type RegisterValues is Data:\n" ++
      "  RegisterValues{username: List&lt;&amp;2,String&gt;,\n" ++
      "    email: List&lt;&amp;2,String&gt;}</code></pre>\n" ++
      "<p>Each input is <code>Form.Unchecked{}</code>, <code>Form.Invalid{reason}</code> or <code>Form.Valid{value}</code>. A required field outside the requested selection remains unchecked. Only a complete, valid input can produce <code>Gen.Registration</code>.</p>\n" ++
      "<p>Raw lists distinguish missing, empty and repeated values. A field marked <code>writeOnly: true</code> or <code>format: password</code> becomes a <code>Form.Secret</code>. Only its validation status reaches the view.</p>"}},
    Book.Section{"attaching", "Run the same rule before every write", Html.Trusted{
      "<p>Define <code>validate</code> in the POST module to add business rules. BWF runs it for every preview and submission. Omit it to use the OpenAPI checks alone.</p>\n" ++
      "<p>The login form sends only the email address with <code>BWF-Validate: email</code>. The generated validator checks the address. Only the final submission checks credentials. In settings, <code>validate</code> checks the image URL and compares the normalized username and email with other accounts. You can keep your own values. A conflict returns <code>username_taken</code> or <code>email_taken</code> on the corresponding field, with status 200 for a preview and 422 on submission.</p>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))\n\ndef action(context: Controller.Context, account: Gen.Registration) -&gt; IO(Gen.RegisterResult(Account.BusinessError)):\n  Gen.Registration{name,email,password} = account\n  do IO&lt;Gen.RegisterResult(Account.BusinessError)&gt;:\n    hash : Result&lt;&amp;1,&amp;1,U32 &amp; String,String&gt; &lt;- Auth.hash(Gen.encode_NewPassword(password))\n    store_account(hash, context, name, email)</code></pre>\n" ++
      "<p>Journal trims the username, checks the length and reserved names again with <code>Gen.make_AccountUsername</code> and queries PostgreSQL. Only a valid submission passes the normalized <code>Gen.Registration</code> to <code>action</code>.</p>"}},
    Book.Section{"messages", "Translate typed errors", Html.Trusted{
      "<p>Use <code>dispatch_localized</code> to read <code>Accept-Language</code> once per request. The generated locale and message types come from <code>messages.mf2.json</code>. Add each key in every locale with the same typed arguments.</p>\n" ++
      "<pre><code data-language=\"bend\">GenRoutes.dispatch_localized(~Form.inline_error, config, request)</code></pre>\n" ++
      "<p>Journal imports <code>components/AccountFields.bend</code> as <code>Fields</code>. Registration and settings share the OpenAPI error messages for usernames. Each view handles its own business errors.</p>\n" ++
      "<pre><code data-language=\"bend\">def username_message(error: Form.Reason&lt;Gen.AccountUsernameError, Account.UsernameError&gt;) -&gt; GenMessages.Message:\n  match error:\n    case Form.Broken{problem}: Fields.username(problem)\n    case Form.Denied{Account.InvalidName{}}: GenMessages.UsernameInvalid{}\n    case Form.Denied{Account.Taken{}}: GenMessages.UsernameTaken{}\n    case Form.Denied{Account.CannotCheck{}}: GenMessages.CheckFailed{}</code></pre>\n" ++
      "<p>The HTML view and JSON response use the same mapping. An unknown constructor, a missing translation or an incomplete match fails the build. The JSON code is the catalog key and stays the same across languages.</p>\n" ++
      "<pre><code data-language=\"bend\">def message(issue: Gen.RegisterIssue&lt;Account.BusinessError&gt;) -&gt; GenMessages.Message:\n  match issue:\n    case Gen.RegisterUsernameIssue{reason}: username_message(reason)\n    case Gen.RegisterEmailIssue{reason}: email_message(reason)\n    case Gen.RegisterPasswordIssue{reason}: Fields.new_password(reason)</code></pre>\n" ++
      "<pre><code data-language=\"json\">{\"valid\":false,\"errors\":[{\"field\":\"username\",\"code\":\"username_taken\",\"message\":\"Username already taken\"}]}</code></pre>"}},
    Book.Section{"rendering", "One view for previews and rejected submissions", Html.Trusted{
      "<p>Open <code>routes/register/get.bend</code>. The last argument of <code>action</code> holds the registration form. On the first visit, each field starts in <code>Form.Unseen</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(locale: GenMessages.Locale, context: Controller.Context, form: Gen.RegisterView&lt;Account.BusinessError&gt;) -&gt; IO(Gen.RegisterPageResponse):\n  do IO&lt;Gen.RegisterPageResponse&gt;:\n    return Gen.RegisterPage200{registration_form(locale, form)}</code></pre>\n" ++
      "<p>When you check a username or submit an invalid form, BWF calls this GET action again with the values and validation results. A preview returns just the form with status 200. A rejected submission returns 422 with the whole page for a browser or just the form for htmx. JSON validation and accepted submissions skip the GET.</p>\n" ++
      "<p>A comment only needs the article slug and <code>form: Gen.CommentView&lt;Draft.CommentBusinessError&gt;</code>. Journal gives the form its own <code>GET /article/{slug}/comments</code>. A preview checks the session and the text without reloading the article or the list of comments. If the article disappears, the insert returns 404 when you publish.</p>\n" ++
      "<p>To show two different forms, add one parameter for each operation. Only the submitted form receives values and errors. If several pages accept the same form, BWF checks the local <code>HX-Current-URL</code> or <code>Referer</code>, then looks for a unique page or a GET at the POST path. An unresolved choice returns 400.</p>"}},
    Book.Section{"theme", "Customizing Error Markup & Placement", Html.Trusted{
      "<p>Write the markup in the GET module. Keep the target in the DOM when there is no error. BWF restores safe values unless you supply an explicit value. A secret exposes its status only.</p>\n" ++
      "<pre><code data-language=\"bend\">def username_feedback(locale: GenMessages.Locale, status: Form.Status&lt;Gen.AccountUsernameError, Account.UsernameError&gt;) -&gt; Html.Html:\n  match status:\n    case Form.Unseen{}: &lt;&gt;&lt;/&gt;\n    case Form.Passed{}: &lt;span class=\"text-sm text-muted-foreground\"&gt;{GenMessages.username_available(locale)}&lt;/span&gt;\n    case Form.Failed{reason}:\n      &lt;ui-field-error id=\"error-username\" data-slot=\"field-error\" data-bwf-error-for=\"username\" match=\"true\" role=\"alert\"&gt;\n        &lt;strong&gt;{GenMessages.translate(locale, username_message(reason))}&lt;/strong&gt;\n      &lt;/ui-field-error&gt;</code></pre>"}},
    Book.Section{"proofs", "Prove which inputs cannot become registrations", Html.Trusted{
      "<p>These two Journal laws cover a password outside the selection and a rejected password. Even when the username and email are valid, <code>Gen.assemble_Register</code> returns <code>None{}</code> in both cases.</p>\n" ++
      "<pre><code data-language=\"bend\">law unchecked_password_cannot_register:\n" ++
      "  for name: Gen.AccountUsername\n" ++
      "  for email: Gen.Email\n" ++
      "  {Gen.assemble_Register(Gen.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Unchecked{}})\n" ++
      "    == None{} : Maybe&lt;&amp;2, Gen.Registration&gt;}\n" ++
      "\n" ++
      "law rejected_password_cannot_register:\n" ++
      "  for name: Gen.AccountUsername\n" ++
      "  for email: Gen.Email\n" ++
      "  for reason: Form.Problem&lt;Gen.NewPasswordError&gt;\n" ++
      "  {Gen.assemble_Register(Gen.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Invalid{reason}})\n" ++
      "    == None{} : Maybe&lt;&amp;2, Gen.Registration&gt;}</code></pre>\n" ++
      "<p>Check the proofs from the BWF repository root. Availability is a separate SQL check. Two requests can still race to claim the same username.</p>\n" ++
      "<pre><code data-language=\"shell\">scripts/bwf check --entry examples/canonical/PROOF.bend</code></pre>"}},
    Book.Section{"conflicts", "Database conflicts", Html.Trusted{
      "<p>Never rely on a preflight <code>SELECT</code> alone to enforce uniqueness: two concurrent signups can both pass the check. Let PostgreSQL’s <code>UNIQUE</code> constraint decide atomically with <code>ON CONFLICT DO NOTHING RETURNING id</code>:</p>\n" ++
      "<pre><code data-language=\"typedsql\">hash = {Gen.UserPasswordHash{digest, Unit{}} : Gen.UserPasswordHash}\n" ++
      "row &lt;- sql \"\"\"\n" ++
      "  INSERT INTO users (username, email, password_hash)\n" ++
      "  VALUES (${username}, ${email}, ${hash})\n" ++
      "  ON CONFLICT DO NOTHING\n" ++
      "  RETURNING id\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>After <code>Done{None{}}</code>, Journal checks the conflicting field. The action can return <code>Fail{Form.Business{Gen.RegistrationFieldEmail{},Account.EmailTaken{}}}</code> to reuse the translated 422 response.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>400 during a preview</h3>\n" ++
      "<p>Send one nonempty header. Remove unknown or duplicate names and fields outside the selection. Let BSX derive <code>hx-params</code>.</p>\n" ++
      "<h3>Error message does not appear next to the input</h3>\n" ++
      "<p>Check the input name, the target of <code>hx-select</code> and the HTML returned by <code>Form.Failed</code>.</p>"}}
  ]}

def validation_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"validation", Unit{}}, "Validation",
    "Vérifiez un champ, un groupe ou le formulaire entier sur la même route POST. Renvoyez du HTML traduit pendant la saisie et appliquez les mêmes règles avant l’écriture.", [
    Book.Section{"introduction", "Comment Journal vérifie une inscription", Html.Trusted{
      "<p>Quand vous saisissez un nom, htmx envoie ce seul champ à <code>POST /register</code>. Journal vérifie sa longueur puis interroge la base. Le même POST traite le JSON et la soumission finale.</p>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))</code></pre>\n" ++
      "<table class=\"validation-lifecycle\"><thead><tr><th scope=\"col\">Fonction</th><th scope=\"col\">Quand BWF l’appelle</th><th scope=\"col\">Résultat</th></tr></thead><tbody>\n" ++
      "<tr><td><code>validate</code></td><td>Après décodage des champs sélectionnés</td><td>Valeurs vérifiées ou erreurs typées</td></tr>\n" ++
      "<tr><td>Réponse</td><td>Toute vérification pendant la saisie, même en cas d’erreur</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td>Réponse</td><td>Soumission invalide</td><td>422 · HTML / JSON</td></tr>\n" ++
      "<tr><td><code>action</code></td><td>Soumission valide</td><td>303 à la création, 422 en cas de conflit</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"contract", "Validation en cours de saisie sur POST /register", Html.Trusted{
      "<p>Pour le HTML, ajoutez à l’action GET un paramètre typé comme <code>Gen.RegisterView&lt;Account.BusinessError&gt;</code> ou fournissez une fonction de rendu HTML typée dans le module POST. Un POST existant sans vue de formulaire reste ordinaire même avec les statuts 200 et 422. Il refuse <code>BWF-Validate</code> avant d’appeler l’action. En JSON seul, BWF reconnaît le schéma de résultat.</p>\n" ++
      "<p>Déclarez le même schéma pour les deux corps de requête. Pour 200 et 422, déclarez HTML, JSON ou les deux. L’objet JSON contient <code>valid</code> et un tableau <code>errors</code>. Chaque élément contient <code>field</code>, <code>code</code> et <code>message</code>.</p>\n" ++
      "<p>Pour <code>POST /articles</code>, Journal déclare un tableau JSON pour la réponse 422. Le client reçoit directement les erreurs par champ. Une validation en cours de saisie renvoie toujours <code>{valid, errors}</code> avec le statut 200. La publication renvoie le slug avec le statut 201.</p>\n" ++
      "<pre><code data-language=\"yaml\">requestBody:\n  required: true\n  content:\n    application/x-www-form-urlencoded:\n      schema: {$ref: '#/components/schemas/Registration'}\n    application/json:\n      schema: {$ref: '#/components/schemas/Registration'}</code></pre>\n" ++
      "<p>Placez ce groupe dans le formulaire. BSX déduit <code>hx-params=\"username\"</code>. Gardez la cible dans le HTML même lorsque le message est vide.</p>\n" ++
      "<pre><code data-language=\"html\">&lt;ui-field&gt;\n" ++
      "  &lt;ui-field-label&gt;Username&lt;/ui-field-label&gt;\n" ++
      "  &lt;ui-input&gt;\n" ++
      "    &lt;input name=\"username\"\n" ++
      "      aria-describedby=\"username-feedback\" hx-post={url(\"/register\")}\n" ++
      "      hx-trigger=\"input changed delay:400ms\" hx-sync=\"this:replace\"\n" ++
      "      hx-headers='{\"BWF-Validate\":\"username\"}'\n" ++
      "      hx-select=\"#username-feedback\" hx-target=\"#username-feedback\"\n" ++
      "      hx-swap=\"outerHTML\" /&gt;\n" ++
      "  &lt;/ui-input&gt;\n" ++
      "  &lt;div id=\"username-feedback\" aria-live=\"polite\"&gt;\n" ++
      "    {username_feedback(locale,username)}\n" ++
      "  &lt;/div&gt;\n" ++
      "&lt;/ui-field&gt;</code></pre>\n" ++
      "<p>Utilisez <code>username,email</code> pour un groupe ou <code>*</code> pour tout le formulaire, secrets compris. Préservez cet en-tête. Son absence déclenche la soumission finale.</p>"}},
    Book.Section{"requests", "Choisir les champs à envoyer", Html.Trusted{
      "<table><thead><tr><th scope=\"col\"><code>BWF-Validate</code></th><th scope=\"col\">Champs</th><th scope=\"col\">Réponse</th></tr></thead><tbody>\n" ++
      "<tr><td><code>username</code></td><td>Nom seul</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td><code>username,email</code></td><td>Les deux, sans mot de passe</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td><code>*</code></td><td>Tous, secrets compris</td><td>200 · HTML / JSON</td></tr>\n" ++
      "<tr><td>Absent</td><td>Tous</td><td>422 · HTML / JSON ou <code>action</code> en cas de succès</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Préservez cet en-tête dans les proxys. Sa suppression transforme une vérification complète en soumission. Voir <a href=\"/fr/chapitres/htmx#validation\">Vérifier un groupe avec htmx</a>.</p>"}},
    Book.Section{"generated", "Types et preuves générés", Html.Trusted{
      "<p>Le schéma <code>NewPassword</code> du chapitre <a href=\"/fr/chapitres/formulaires#schema\">Formulaires</a> fixe la longueur entre 8 et 256 points de code. BWF génère un constructeur qui renvoie un résultat et un type qui porte la preuve.</p>\n" ++
      "<pre><code data-language=\"bend\">def valid_NewPassword(+value: String) -&gt; Bool:\n" ++
      "  Nat.is_ge(String.length(value), 8n) &amp;&amp; Nat.is_le(String.length(value), 256n)\n" ++
      "\n" ++
      "type NewPassword is Data:\n" ++
      "  NewPassword{value: String, -proof: Url.Proof(valid_NewPassword(value))}\n" ++
      "\n" ++
      "type NewPasswordError is Data:\n" ++
      "  NewPasswordTooShort{minimum: Nat}\n" ++
      "  NewPasswordTooLong{maximum: Nat}\n" ++
      "\n" ++
      "def refine_NewPassword(+value: String) -&gt; Result&lt;&amp;2,&amp;2,NewPasswordError,NewPassword&gt;:\n" ++
      "  do Result&lt;&amp;2,&amp;2,NewPasswordError,NewPassword&gt;:\n" ++
      "    proof : Url.Proof(valid_NewPassword(value)) &lt;- prove_NewPassword(Nat.is_ge(String.length(value), 8n), Nat.is_le(String.length(value), 256n))\n" ++
      "    return NewPassword{value,proof}</code></pre>\n" ++
      "<p><code>Gen.refine_NewPassword(raw)</code> renvoie l’erreur typée ou la valeur avec sa preuve. <code>Gen.make_NewPassword</code> conserve une erreur texte pour les appels existants. Vérifiez à nouveau toute valeur transformée.</p>\n" ++
      "<pre><code data-language=\"bend\">type RegisterInput is Data:\n" ++
      "  RegisterInput{username: Form.Checked&lt;AccountUsername, AccountUsernameError&gt;,\n" ++
      "    email: Form.Checked&lt;Email, EmailError&gt;,\n" ++
      "    password: Form.Checked&lt;NewPassword, NewPasswordError&gt;}\n" ++
      "\n" ++
      "type RegisterValues is Data:\n" ++
      "  RegisterValues{username: List&lt;&amp;2,String&gt;,\n" ++
      "    email: List&lt;&amp;2,String&gt;}</code></pre>\n" ++
      "<p>Chaque champ vaut <code>Form.Unchecked{}</code>, <code>Form.Invalid{reason}</code> ou <code>Form.Valid{value}</code>. Un champ obligatoire hors sélection reste non vérifié. Seule une saisie complète et valide permet de construire <code>Gen.Registration</code>.</p>\n" ++
      "<p>Les listes brutes distinguent une valeur absente, vide ou répétée. Un champ marqué <code>writeOnly: true</code> ou <code>format: password</code> devient un <code>Form.Secret</code>. Seul son état de validation atteint la vue.</p>"}},
    Book.Section{"attaching", "Vérifier la même règle avant chaque écriture", Html.Trusted{
      "<p>Définissez <code>validate</code> dans le module POST pour ajouter des règles métier. BWF l’appelle à chaque vérification et soumission. Omettez cette fonction pour utiliser les seuls contrôles OpenAPI.</p>\n" ++
      "<p>Le formulaire de connexion envoie uniquement l’adresse avec <code>BWF-Validate: email</code>. Le validateur généré contrôle son format. Seule la soumission finale vérifie les identifiants. Dans les réglages, <code>validate</code> vérifie l’URL de l’image et compare le nom et l’adresse normalisés aux autres comptes. Vous pouvez conserver vos propres valeurs. Un conflit renvoie <code>username_taken</code> ou <code>email_taken</code> sur le champ concerné, avec le statut 200 pendant la saisie et 422 à la soumission.</p>\n" ++
      "<pre><code data-language=\"bend\">def validate(context: Controller.Context, input: Gen.RegisterInput) -&gt; IO(Gen.RegisterValidation(Account.BusinessError)):\n  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))\n\ndef action(context: Controller.Context, account: Gen.Registration) -&gt; IO(Gen.RegisterResult(Account.BusinessError)):\n  Gen.Registration{name,email,password} = account\n  do IO&lt;Gen.RegisterResult(Account.BusinessError)&gt;:\n    hash : Result&lt;&amp;1,&amp;1,U32 &amp; String,String&gt; &lt;- Auth.hash(Gen.encode_NewPassword(password))\n    store_account(hash, context, name, email)</code></pre>\n" ++
      "<p>Journal retire les espaces autour du nom, vérifie à nouveau la longueur et les noms réservés avec <code>Gen.make_AccountUsername</code> et interroge PostgreSQL. Seule une soumission valide transmet à <code>action</code> la valeur normalisée de type <code>Gen.Registration</code>.</p>"}},
    Book.Section{"messages", "Traduire les erreurs typées", Html.Trusted{
      "<p>Utilisez <code>dispatch_localized</code> pour lire <code>Accept-Language</code> une fois par requête. Le catalogue <code>messages.mf2.json</code> fournit les types de langue et de message. Ajoutez chaque clé dans toutes les langues avec les mêmes arguments typés.</p>\n" ++
      "<pre><code data-language=\"bend\">GenRoutes.dispatch_localized(~Form.inline_error, config, request)</code></pre>\n" ++
      "<p>Journal importe <code>components/AccountFields.bend</code> sous le nom <code>Fields</code>. L’inscription et les réglages partagent les messages des contraintes OpenAPI du nom d’utilisateur. Chaque vue traite ses propres erreurs métier.</p>\n" ++
      "<pre><code data-language=\"bend\">def username_message(error: Form.Reason&lt;Gen.AccountUsernameError, Account.UsernameError&gt;) -&gt; GenMessages.Message:\n  match error:\n    case Form.Broken{problem}: Fields.username(problem)\n    case Form.Denied{Account.InvalidName{}}: GenMessages.UsernameInvalid{}\n    case Form.Denied{Account.Taken{}}: GenMessages.UsernameTaken{}\n    case Form.Denied{Account.CannotCheck{}}: GenMessages.CheckFailed{}</code></pre>\n" ++
      "<p>Le HTML et le JSON partagent la même correspondance. Un constructeur inconnu, une traduction absente ou un motif oublié font échouer la compilation. Le code JSON reprend la clé du catalogue et reste identique dans toutes les langues.</p>\n" ++
      "<pre><code data-language=\"bend\">def message(issue: Gen.RegisterIssue&lt;Account.BusinessError&gt;) -&gt; GenMessages.Message:\n  match issue:\n    case Gen.RegisterUsernameIssue{reason}: username_message(reason)\n    case Gen.RegisterEmailIssue{reason}: email_message(reason)\n    case Gen.RegisterPasswordIssue{reason}: Fields.new_password(reason)</code></pre>\n" ++
      "<pre><code data-language=\"json\">{\"valid\":false,\"errors\":[{\"field\":\"username\",\"code\":\"username_taken\",\"message\":\"Ce nom est déjà utilisé\"}]}</code></pre>"}},
    Book.Section{"rendering", "Une vue pour la saisie et les rejets", Html.Trusted{
      "<p>Ouvrez <code>routes/register/get.bend</code>. Le dernier argument de <code>action</code> contient le formulaire d’inscription. À la première visite, chaque champ est dans l’état <code>Form.Unseen</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(locale: GenMessages.Locale, context: Controller.Context, form: Gen.RegisterView&lt;Account.BusinessError&gt;) -&gt; IO(Gen.RegisterPageResponse):\n  do IO&lt;Gen.RegisterPageResponse&gt;:\n    return Gen.RegisterPage200{registration_form(locale, form)}</code></pre>\n" ++
      "<p>Quand vous vérifiez un nom ou envoyez un formulaire invalide, BWF rappelle cette action GET avec les valeurs et les résultats de validation. Une vérification renvoie uniquement le formulaire en 200. Après un refus, le navigateur reçoit la page en 422 et htmx reçoit le formulaire en 422. La validation JSON et les soumissions acceptées évitent le rappel du GET.</p>\n" ++
      "<p>Le formulaire de commentaire a besoin du slug et de <code>form: Gen.CommentView&lt;Draft.CommentBusinessError&gt;</code>. Journal lui donne son propre <code>GET /article/{slug}/comments</code>. La vérification contrôle la session et le texte sans relire l’article ni la liste des commentaires. Si l’article disparaît, l’insertion renvoie une 404 à la publication.</p>\n" ++
      "<p>Pour afficher deux formulaires différents, ajoutez un paramètre par opération. Seul le formulaire envoyé reçoit les valeurs et les erreurs. Si plusieurs pages acceptent le même formulaire, BWF vérifie l’URL locale de <code>HX-Current-URL</code> ou du <code>Referer</code>, puis cherche une page unique ou le GET du même chemin que le POST. Une ambiguïté persistante renvoie une erreur 400.</p>"}},
    Book.Section{"theme", "Personnaliser le rendu et l’emplacement", Html.Trusted{
      "<p>Écrivez le HTML dans le module GET. Gardez la cible dans le DOM même sans erreur. BWF restaure les valeurs non sensibles sauf si vous fournissez une valeur explicite. Un champ secret expose uniquement son état.</p>\n" ++
      "<pre><code data-language=\"bend\">def username_feedback(locale: GenMessages.Locale, status: Form.Status&lt;Gen.AccountUsernameError, Account.UsernameError&gt;) -&gt; Html.Html:\n  match status:\n    case Form.Unseen{}: &lt;&gt;&lt;/&gt;\n    case Form.Passed{}: &lt;span class=\"text-sm text-muted-foreground\"&gt;{GenMessages.username_available(locale)}&lt;/span&gt;\n    case Form.Failed{reason}:\n      &lt;ui-field-error id=\"error-username\" data-slot=\"field-error\" data-bwf-error-for=\"username\" match=\"true\" role=\"alert\"&gt;\n        &lt;strong&gt;{GenMessages.translate(locale, username_message(reason))}&lt;/strong&gt;\n      &lt;/ui-field-error&gt;</code></pre>"}},
    Book.Section{"proofs", "Prouver les conditions de construction d’une inscription", Html.Trusted{
      "<p>Ces deux lois de Journal couvrent le mot de passe hors sélection et le mot de passe rejeté. Même si le nom et l’adresse sont valides, <code>Gen.assemble_Register</code> renvoie <code>None{}</code> dans les deux cas.</p>\n" ++
      "<pre><code data-language=\"bend\">law unchecked_password_cannot_register:\n" ++
      "  for name: Gen.AccountUsername\n" ++
      "  for email: Gen.Email\n" ++
      "  {Gen.assemble_Register(Gen.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Unchecked{}})\n" ++
      "    == None{} : Maybe&lt;&amp;2, Gen.Registration&gt;}\n" ++
      "\n" ++
      "law rejected_password_cannot_register:\n" ++
      "  for name: Gen.AccountUsername\n" ++
      "  for email: Gen.Email\n" ++
      "  for reason: Form.Problem&lt;Gen.NewPasswordError&gt;\n" ++
      "  {Gen.assemble_Register(Gen.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Invalid{reason}})\n" ++
      "    == None{} : Maybe&lt;&amp;2, Gen.Registration&gt;}</code></pre>\n" ++
      "<p>Vérifiez les preuves depuis la racine du dépôt BWF. La disponibilité du nom relève d’une vérification SQL distincte. Deux requêtes concurrentes peuvent encore demander le même nom.</p>\n" ++
      "<pre><code data-language=\"shell\">scripts/bwf check --entry examples/canonical/PROOF.bend</code></pre>"}},
    Book.Section{"conflicts", "Conflits d’unicité", Html.Trusted{
      "<p>Ne vous fiez jamais à un simple <code>SELECT</code> préalable pour vérifier l’unicité : deux inscriptions simultanées peuvent passer toutes les deux. Laissez la contrainte <code>UNIQUE</code> PostgreSQL trancher de façon atomique avec <code>ON CONFLICT DO NOTHING RETURNING id</code> :</p>\n" ++
      "<pre><code data-language=\"typedsql\">hash = {Gen.UserPasswordHash{digest, Unit{}} : Gen.UserPasswordHash}\n" ++
      "row &lt;- sql \"\"\"\n" ++
      "  INSERT INTO users (username, email, password_hash)\n" ++
      "  VALUES (${username}, ${email}, ${hash})\n" ++
      "  ON CONFLICT DO NOTHING\n" ++
      "  RETURNING id\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Après <code>Done{None{}}</code>, Journal identifie le champ en conflit. L’action peut renvoyer <code>Fail{Form.Business{Gen.RegistrationFieldEmail{},Account.EmailTaken{}}}</code> pour réutiliser le rendu traduit en 422.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Erreur 400 pendant la saisie</h3>\n" ++
      "<p>Envoyez un seul en-tête non vide. Retirez les noms inconnus ou répétés et les champs hors sélection. Laissez BSX déduire <code>hx-params</code>.</p>\n" ++
      "<h3>Le message d’erreur n’apparaît pas près du champ</h3>\n" ++
      "<p>Vérifiez le nom du champ, la cible de <code>hx-select</code> et le HTML renvoyé dans le cas <code>Form.Failed</code>.</p>"}}
  ]}
