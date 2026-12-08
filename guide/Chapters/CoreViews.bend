import Base
import ../../libs/html/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def views_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"vues-html", Unit{}}, "Views & HTML",
    "Write type-checked inline HTML directly inside .bend route files and helpers, compose components, customize document heads, and configure layouts and error pages.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF supports inline HTML syntax directly inside ordinary <code>.bend</code> modules — including inside <code>routes/.../&lt;verb&gt;.bend</code> right alongside Typed SQL queries and <code>def action</code>, with no separate template extension.</p>\n" ++
      "<p>During staging, any <code>.bend</code> file importing <code>Bwf.Html as Html</code> has its markup lowered into ordinary <code>Html.Html</code> constructors before Bend typechecks the file. Because views are plain Bend functions:</p>\n" ++
      "<ul>\n" ++
      "<li>Component props are normal typed function parameters — forgetting a field or passing the wrong type fails compilation.</li>\n" ++
      "<li>All interpolated <code>{text}</code> expressions are automatically HTML-escaped by <code>Html.render</code>, preventing XSS by default.</li>\n" ++
      "<li>Typed <code>url(\"...\")</code> expressions inside <code>href</code>, <code>action</code>, and <code>hx-*</code> are checked against <code>openapi.yaml</code> at build time.</li>\n" ++
      "</ul>"}},
    Book.Section{"components", "Components & Composition", Html.Trusted{
      "<p>Import <code>Bwf.Html as Html</code> and <code>Bwf.Text as Text</code> in any <code>.bend</code> file that renders markup. Any function returning <code>Html.Html</code> can be interpolated as a child inside another tag:</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import Bwf.Html as Html\n" ++
      "import Bwf.Text as Text\n" ++
      "\n" ++
      "def badge(label: String) -&gt; Html.Html:\n" ++
      "  &lt;span class=\"tag\"&gt;{label}&lt;/span&gt;\n" ++
      "\n" ++
      "def heading(title: String, category: String) -&gt; Html.Html:\n" ++
      "  &lt;header&gt;\n" ++
      "    &lt;h1&gt;{title}&lt;/h1&gt;\n" ++
      "    {badge(category)}\n" ++
      "  &lt;/header&gt;</code></pre>\n" ++
      "<p>When two routes share markup, either import one route from the other (for example <code>routes/register/post.bend</code> importing <code>./get.bend</code> to re-render the form on validation errors) or place shared UI helpers in a non-verb companion module like <code>routes/Feed.bend</code>.</p>\n" ++
      "<h3>Escaping and trusted HTML</h3>\n" ++
      "<p>Interpolating a <code>String</code> like <code>\"&lt;script&gt;\"</code> emits <code>&amp;lt;script&amp;gt;</code>. Only wrap pre-sanitized HTML in <code>Html.Trusted{...}</code> when you deliberately need raw markup.</p>"}},
    Book.Section{"fragments", "Fragments & Lists", Html.Trusted{
      "<p>Use a fragment <code>&lt;&gt;...&lt;/&gt;</code> to return sibling elements without adding an extra wrapper tag to the DOM. Fragments are also the natural return value when recursively rendering a list:</p>\n" ++
      "<pre><code data-language=\"bend\">def tag_list(tags: List&lt;&amp;2, String&gt;) -&gt; Html.Html:\n" ++
      "  match tags:\n" ++
      "    case Nil{}: &lt;&gt;&lt;/&gt;\n" ++
      "    case tag &lt;&gt; rest: &lt;&gt;{badge(tag)}{tag_list(rest)}&lt;/&gt;\n" ++
      "\n" ++
      "def discussion(rows: List&lt;&amp;2, Api.Comment&gt;) -&gt; Html.Html:\n" ++
      "  match rows:\n" ++
      "    case Nil{}: &lt;p&gt;No comments yet.&lt;/p&gt;\n" ++
      "    case first &lt;&gt; rest: render_comments(first &lt;&gt; rest)</code></pre>\n" ++
      "<div class=\"note\"><p>Check for an empty list <strong>before</strong> entering recursion so the empty-state message does not also render after the last item.</p></div>"}},
    Book.Section{"layouts", "Layouts, &lt;head&gt; Merging & Standalone Pages", Html.Trusted{
      "<p>Define your shared layout in <code>main.bend</code> and pass it to <code>Router.dispatch(~layout, Routes.endpoints(), config, request)</code>. Every page response passes its body to this layout:</p>\n" ++
      "<pre><code data-language=\"bend\">def layout(body: Html.Html) -&gt; Html.Html:\n" ++
      "  &lt;html lang=\"en\"&gt;\n" ++
      "    &lt;head&gt;\n" ++
      "      &lt;meta charset=\"utf-8\" /&gt;\n" ++
      "      &lt;title&gt;My App&lt;/title&gt;\n" ++
      "      &lt;link rel=\"stylesheet\" href={Static.asset_path(\"app.css\")} /&gt;\n" ++
      "    &lt;/head&gt;\n" ++
      "    &lt;body&gt;&lt;main&gt;{body}&lt;/main&gt;&lt;/body&gt;\n" ++
      "  &lt;/html&gt;</code></pre>\n" ++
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
      "<p>If a view returns a single root <code>&lt;html&gt;</code> element, BWF skips the shared layout, renders the document directly, and prepends <code>&lt;!doctype html&gt;</code>.</p>"}},
    Book.Section{"errors", "Custom Error Pages", Html.Trusted{
      "<p>By default, BWF renders built-in HTML pages for framework-level <code>404</code> and <code>500</code> errors (and JSON <code>{\"statusCode\", \"message\"}</code> when <code>Accept</code> prefers JSON). Supply your own error views in <code>main.bend</code> with <code>Router.dispatch_with_errors</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">import Bwf.ErrorPage as ErrorPage\n" ++
      "\n" ++
      "Router.dispatch_with_errors(\n" ++
      "  ~layout,\n" ++
      "  ErrorPage.Views{Some{not_found()}, Some{unavailable()}},\n" ++
      "  Routes.endpoints(), config, request)</code></pre>\n" ++
      "<p>Pass <code>None{}</code> for any status you want BWF to keep rendering with its default view. A custom <code>500</code> page can return a standalone <code>&lt;html&gt;</code> document so it stays independent of layout dependencies.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Braces in literal text inside HTML</h3>\n" ++
      "<p>Because <code>{...}</code> starts a Bend expression, wrap literal text containing braces or special characters in a Bend string expression: <code>{\"{\" ++ \"id\" ++ \"}\"}</code>.</p>\n" ++
      "<h3>Missing <code>Text</code> import in a <code>.bend</code> file</h3>\n" ++
      "<p>HTML lowering references <code>Text</code> helpers when interpolating attributes and strings. Keep <code>import Bwf.Text as Text</code> at the top of each <code>.bend</code> module.</p>"}}
  ]}

def views_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"vues-html", Unit{}}, "Vues et HTML",
    "Écrire du HTML en ligne vérifié par le compilateur directement dans vos fichiers de route .bend, composer des composants, personnaliser le head et configurer layouts et pages d’erreur.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF prend en charge la syntaxe HTML en ligne directement dans les modules <code>.bend</code> ordinaires — y compris dans <code>routes/.../&lt;verbe&gt;.bend</code> aux côtés des requêtes Typed SQL et de <code>def action</code>, sans extension de gabarit séparée.</p>\n" ++
      "<p>Avant la vérification de types, tout fichier <code>.bend</code> important <code>Bwf.Html as Html</code> voit son balisage transformé en constructeurs <code>Html.Html</code> ordinaires. Comme une vue est une simple fonction Bend :</p>\n" ++
      "<ul>\n" ++
      "<li>Les propriétés d’un composant sont des paramètres Bend typés : oublier une donnée ou passer le mauvais type échoue à la compilation.</li>\n" ++
      "<li>Toute expression <code>{texte}</code> interpolée est automatiquement échappée par <code>Html.render</code>, protégeant contre les injections XSS par défaut.</li>\n" ++
      "<li>Les expressions <code>url(\"...\")</code> dans <code>href</code>, <code>action</code> et <code>hx-*</code> sont vérifiées contre <code>openapi.yaml</code> dès le build.</li>\n" ++
      "</ul>"}},
    Book.Section{"components", "Composants et composition", Html.Trusted{
      "<p>Importez <code>Bwf.Html as Html</code> et <code>Bwf.Text as Text</code> dans tout fichier <code>.bend</code> contenant du HTML en ligne. Toute fonction renvoyant <code>Html.Html</code> s’insère directement comme enfant d’une balise :</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import Bwf.Html as Html\n" ++
      "import Bwf.Text as Text\n" ++
      "\n" ++
      "def badge(label: String) -&gt; Html.Html:\n" ++
      "  &lt;span class=\"tag\"&gt;{label}&lt;/span&gt;\n" ++
      "\n" ++
      "def heading(title: String, category: String) -&gt; Html.Html:\n" ++
      "  &lt;header&gt;\n" ++
      "    &lt;h1&gt;{title}&lt;/h1&gt;\n" ++
      "    {badge(category)}\n" ++
      "  &lt;/header&gt;</code></pre>\n" ++
      "<p>Lorsque deux routes partagent du balisage, importez simplement une route depuis l’autre (par ex. <code>routes/register/post.bend</code> qui importe <code>./get.bend</code> pour réafficher le formulaire en cas d’erreur) ou placez les helpers communs dans un fichier compagnon non-verbe comme <code>routes/Feed.bend</code>.</p>\n" ++
      "<h3>Échappement et HTML brut</h3>\n" ++
      "<p>Interpoler un <code>String</code> contenant <code>\"&lt;script&gt;\"</code> produit <code>&amp;lt;script&amp;gt;</code>. N’utilisez <code>Html.Trusted{...}</code> que pour du HTML déjà assaini.</p>"}},
    Book.Section{"fragments", "Fragments et listes", Html.Trusted{
      "<p>Un fragment <code>&lt;&gt;...&lt;/&gt;</code> regroupe plusieurs éléments frères sans ajouter de conteneur dans le DOM. C’est aussi la forme naturelle pour parcourir une liste :</p>\n" ++
      "<pre><code data-language=\"bend\">def tag_list(tags: List&lt;&amp;2, String&gt;) -&gt; Html.Html:\n" ++
      "  match tags:\n" ++
      "    case Nil{}: &lt;&gt;&lt;/&gt;\n" ++
      "    case tag &lt;&gt; rest: &lt;&gt;{badge(tag)}{tag_list(rest)}&lt;/&gt;\n" ++
      "\n" ++
      "def discussion(rows: List&lt;&amp;2, Api.Comment&gt;) -&gt; Html.Html:\n" ++
      "  match rows:\n" ++
      "    case Nil{}: &lt;p&gt;Aucun commentaire pour le moment.&lt;/p&gt;\n" ++
      "    case first &lt;&gt; rest: render_comments(first &lt;&gt; rest)</code></pre>\n" ++
      "<div class=\"note\"><p>Testez la liste vide <strong>avant</strong> d’entrer dans la récursion, sinon le message d’état vide apparaîtra aussi sous le dernier élément.</p></div>"}},
    Book.Section{"layouts", "Layouts, fusion du &lt;head&gt; et pages autonomes", Html.Trusted{
      "<p>Définissez votre layout commun dans <code>main.bend</code> et passez-le à <code>Router.dispatch(~layout, Routes.endpoints(), config, request)</code>. Chaque réponse de page lui transmet son contenu :</p>\n" ++
      "<pre><code data-language=\"bend\">def layout(body: Html.Html) -&gt; Html.Html:\n" ++
      "  &lt;html lang=\"fr\"&gt;\n" ++
      "    &lt;head&gt;\n" ++
      "      &lt;meta charset=\"utf-8\" /&gt;\n" ++
      "      &lt;title&gt;Mon App&lt;/title&gt;\n" ++
      "      &lt;link rel=\"stylesheet\" href={Static.asset_path(\"app.css\")} /&gt;\n" ++
      "    &lt;/head&gt;\n" ++
      "    &lt;body&gt;&lt;main&gt;{body}&lt;/main&gt;&lt;/body&gt;\n" ++
      "  &lt;/html&gt;</code></pre>\n" ++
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
      "<p>Si une vue renvoie un unique élément racine <code>&lt;html&gt;</code>, BWF n’applique pas le layout commun, rend le document tel quel et ajoute <code>&lt;!doctype html&gt;</code>.</p>"}},
    Book.Section{"errors", "Pages d’erreur personnalisées", Html.Trusted{
      "<p>Par défaut, BWF fournit des pages HTML intégrées pour les erreurs <code>404</code> et <code>500</code> du framework (et du JSON <code>{\"statusCode\", \"message\"}</code> si <code>Accept</code> préfère JSON). Remplacez-les dans <code>main.bend</code> avec <code>Router.dispatch_with_errors</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">import Bwf.ErrorPage as ErrorPage\n" ++
      "\n" ++
      "Router.dispatch_with_errors(\n" ++
      "  ~layout,\n" ++
      "  ErrorPage.Views{Some{not_found()}, Some{unavailable()}},\n" ++
      "  Routes.endpoints(), config, request)</code></pre>\n" ++
      "<p>Passez <code>None{}</code> pour conserver la page intégrée d’un statut. Une page <code>500</code> personnalisée peut renvoyer un document <code>&lt;html&gt;</code> autonome pour rester indépendante du layout.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Accolades littérales dans du texte HTML</h3>\n" ++
      "<p>Comme <code>{...}</code> ouvre une expression Bend, placez le texte contenant des accolades dans une chaîne Bend : <code>{\"{\" ++ \"id\" ++ \"}\"}</code>.</p>\n" ++
      "<h3>Import <code>Text</code> manquant dans un fichier <code>.bend</code></h3>\n" ++
      "<p>La transformation HTML utilise des helpers du module <code>Text</code>. Conservez <code>import Bwf.Text as Text</code> en tête de chaque module <code>.bend</code>.</p>"}}
  ]}

def forms_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"formulaires", Unit{}}, "Forms",
    "Declare HTML form payloads in OpenAPI, receive typed Bend records in controllers, and rely on automatic CSRF token injection and verification.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>HTML forms in BWF follow standard browser semantics: plain <code>&lt;form method=\"post\"&gt;</code> elements with named inputs that work without JavaScript and upgrade smoothly with htmx.</p>\n" ++
      "<p>Rather than reading untyped string fields one by one inside your controller, you declare the form schema once in <code>openapi.yaml</code> under <code>application/x-www-form-urlencoded</code>. BWF generates the Bend record, decodes incoming form bodies at the HTTP boundary, and handles CSRF protection automatically on every local POST form.</p>"}},
    Book.Section{"schema", "Declaring a Form Contract", Html.Trusted{
      "<p>Define the form fields in <code>components/schemas</code> and attach them to a <code>POST</code> operation:</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /editor/{slug}:\n" ++
      "    post:\n" ++
      "      operationId: updateArticle\n" ++
      "      x-bwf-access: signed-in\n" ++
      "      x-bwf-response-type: ArticleWrite\n" ++
      "      requestBody:\n" ++
      "        required: true\n" ++
      "        content:\n" ++
      "          application/x-www-form-urlencoded:\n" ++
      "            schema: { $ref: '#/components/schemas/ArticleForm' }\n" ++
      "      responses:\n" ++
      "        '303': { $ref: '#/components/responses/Redirect' }\n" ++
      "        '422': { $ref: '#/components/responses/422' }\n" ++
      "components:\n" ++
      "  schemas:\n" ++
      "    ArticleForm:\n" ++
      "      type: object\n" ++
      "      required: [title, description, body]\n" ++
      "      properties:\n" ++
      "        title:       { type: string, minLength: 1, maxLength: 200 }\n" ++
      "        description: { type: string, minLength: 1, maxLength: 500 }\n" ++
      "        body:        { type: string, minLength: 1 }\n" ++
      "        topics:      { type: string }</code></pre>\n" ++
      "<p>The generated action signature receives <code>input: Api.ArticleForm</code> directly, with optional fields like <code>topics</code> typed as <code>Maybe&lt;&amp;2, String&gt;</code>.</p>"}},
    Book.Section{"markup", "Writing the Form in HTML", Html.Trusted{
      "<p>Match each control’s <code>name</code> attribute to a property of the schema and point <code>action</code> at a typed <code>url(...)</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;form method=\"post\" action={url(\"/editor/{slug}\")}&gt;\n" ++
      "  &lt;label&gt;Title\n" ++
      "    &lt;input name=\"title\" value={title} maxlength=\"200\" required /&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;label&gt;Description\n" ++
      "    &lt;input name=\"description\" value={description} maxlength=\"500\" required /&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;label&gt;Body\n" ++
      "    &lt;textarea name=\"body\" required&gt;{body}&lt;/textarea&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Save article&lt;/button&gt;\n" ++
      "&lt;/form&gt;</code></pre>\n" ++
      "<p>At build time, BWF validates the form’s controls (<code>&lt;input&gt;</code>, <code>&lt;textarea&gt;</code>, <code>&lt;select&gt;</code>, and named <code>&lt;button&gt;</code> elements) against the OpenAPI <code>requestBody</code> schema — rejecting typos, missing required fields, and scalar-vs-array mismatches during <code>scripts/bwf check</code>.</p>\n" ++
      "<p>For <code>GET</code> search or filter forms (e.g. <code>&lt;form method=\"get\" action={url(\"/\")}&gt;</code>), the browser encodes named inputs into the query string and BWF decodes them into the operation’s generated query record.</p>"}},
    Book.Section{"csrf", "Automatic CSRF Protection", Html.Trusted{
      "<p>You never manually render hidden CSRF inputs in HTML views:</p>\n" ++
      "<ol>\n" ++
      "<li>When rendering a page or fragment for an operation with <code>x-bwf-access: session</code> or <code>signed-in</code>, BWF walks the HTML tree and injects <code>&lt;input type=\"hidden\" name=\"_csrf\" value=\"...\" /&gt;</code> into every local <code>POST</code> form, and attaches the CSRF token for typed htmx mutations (<code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, <code>hx-delete</code>).</li>\n" ++
      "<li>When the form or htmx request is submitted, the router verifies that <code>_csrf</code> (or the <code>X-CSRF-Token</code> header) matches the active server-side session before invoking your action.</li>\n" ++
      "<li>If the token is missing or invalid, BWF rejects the request with <code>403 Forbidden</code>.</li>\n" ++
      "</ol>\n" ++
      "<div class=\"note\"><p>Make sure the <code>GET</code> route that renders a login or registration form uses <code>x-bwf-access: session</code> (not <code>public</code> or <code>visitor</code>) so an anonymous session exists to bind the CSRF token.</p></div>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3><code>403 Forbidden</code> on form submit</h3>\n" ++
      "<p>Inspect the rendered HTML to confirm <code>&lt;input type=\"hidden\" name=\"_csrf\"&gt;</code> is present. If it is missing, check that the <code>GET</code> route rendering the form uses <code>x-bwf-access: session</code> or <code>signed-in</code>.</p>\n" ++
      "<h3><code>422 Unprocessable Entity</code> before the controller runs</h3>\n" ++
      "<p>A required property in <code>openapi.yaml</code> is missing from the submitted form or violates schema bounds (such as <code>maxLength</code>). Verify every HTML <code>name</code> matches the OpenAPI property name exactly. For inline validation messages, see <a href=\"/chapitres/validation\">Validation</a>.</p>"}}
  ]}

def forms_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"formulaires", Unit{}}, "Formulaires",
    "Déclarer les formulaires HTML dans OpenAPI, recevoir des records Bend typés dans les contrôleurs et bénéficier de la protection CSRF automatique.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Les formulaires BWF s’appuient sur le fonctionnement natif du navigateur : des balises <code>&lt;form method=\"post\"&gt;</code> ordinaires qui marchent sans JavaScript et s’enrichissent progressivement avec htmx.</p>\n" ++
      "<p>Au lieu d’extraire des chaînes une par une dans votre contrôleur, vous déclarez le schéma du formulaire une seule fois dans <code>openapi.yaml</code> sous <code>application/x-www-form-urlencoded</code>. BWF génère le record Bend, décode la soumission à la frontière HTTP et injecte/vérifie automatiquement le jeton CSRF sur chaque formulaire POST local.</p>"}},
    Book.Section{"schema", "Déclarer le contrat d’un formulaire", Html.Trusted{
      "<p>Définissez les champs dans <code>components/schemas</code> et associez-les à une opération <code>POST</code> :</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /editor/{slug}:\n" ++
      "    post:\n" ++
      "      operationId: updateArticle\n" ++
      "      x-bwf-access: signed-in\n" ++
      "      x-bwf-response-type: ArticleWrite\n" ++
      "      requestBody:\n" ++
      "        required: true\n" ++
      "        content:\n" ++
      "          application/x-www-form-urlencoded:\n" ++
      "            schema: { $ref: '#/components/schemas/ArticleForm' }\n" ++
      "      responses:\n" ++
      "        '303': { $ref: '#/components/responses/Redirect' }\n" ++
      "        '422': { $ref: '#/components/responses/422' }\n" ++
      "components:\n" ++
      "  schemas:\n" ++
      "    ArticleForm:\n" ++
      "      type: object\n" ++
      "      required: [title, description, body]\n" ++
      "      properties:\n" ++
      "        title:       { type: string, minLength: 1, maxLength: 200 }\n" ++
      "        description: { type: string, minLength: 1, maxLength: 500 }\n" ++
      "        body:        { type: string, minLength: 1 }\n" ++
      "        topics:      { type: string }</code></pre>\n" ++
      "<p>L’action reçoit directement <code>input: Api.ArticleForm</code>, avec les champs facultatifs (comme <code>topics</code>) typés en <code>Maybe&lt;&amp;2, String&gt;</code>.</p>"}},
    Book.Section{"markup", "Écrire le formulaire en HTML", Html.Trusted{
      "<p>Faites correspondre l’attribut <code>name</code> de chaque champ au schéma et pointez <code>action</code> vers un <code>url(...)</code> typé :</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;form method=\"post\" action={url(\"/editor/{slug}\")}&gt;\n" ++
      "  &lt;label&gt;Titre\n" ++
      "    &lt;input name=\"title\" value={title} maxlength=\"200\" required /&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;label&gt;Description\n" ++
      "    &lt;input name=\"description\" value={description} maxlength=\"500\" required /&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;label&gt;Contenu\n" ++
      "    &lt;textarea name=\"body\" required&gt;{body}&lt;/textarea&gt;\n" ++
      "  &lt;/label&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Enregistrer&lt;/button&gt;\n" ++
      "&lt;/form&gt;</code></pre>\n" ++
      "<p>À la compilation, BWF vérifie les contrôles du formulaire (<code>&lt;input&gt;</code>, <code>&lt;textarea&gt;</code>, <code>&lt;select&gt;</code> et <code>&lt;button&gt;</code> nommés) par rapport au schéma <code>requestBody</code> d’OpenAPI — rejetant dès <code>scripts/bwf check</code> les fautes de frappe, champs requis manquants et incompatibilités scalaire/tableau.</p>\n" ++
      "<p>Pour un formulaire de recherche ou de filtre en <code>GET</code> (ex. <code>&lt;form method=\"get\" action={url(\"/\")}&gt;</code>), le navigateur encode les champs nommés en query string et BWF les décode dans le record de query généré.</p>"}},
    Book.Section{"csrf", "Protection CSRF automatique", Html.Trusted{
      "<p>Vous n’avez jamais à écrire le champ caché CSRF à la main dans vos vues HTML :</p>\n" ++
      "<ol>\n" ++
      "<li>Lors du rendu d’une page ou d’un fragment pour une route <code>x-bwf-access: session</code> ou <code>signed-in</code>, BWF parcourt l’arbre HTML, insère <code>&lt;input type=\"hidden\" name=\"_csrf\" value=\"...\" /&gt;</code> dans chaque formulaire <code>POST</code> local et transmet le jeton CSRF aux mutations htmx typées (<code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, <code>hx-delete</code>).</li>\n" ++
      "<li>À la soumission du formulaire ou de la requête htmx, le routeur vérifie que <code>_csrf</code> (ou l’en-tête <code>X-CSRF-Token</code>) correspond à la session serveur active avant d’appeler votre action.</li>\n" ++
      "<li>Si le jeton manque ou ne correspond pas, BWF renvoie <code>403 Forbidden</code>.</li>\n" ++
      "</ol>\n" ++
      "<div class=\"note\"><p>Veillez à ce que la route <code>GET</code> qui affiche un formulaire de connexion ou d’inscription déclare <code>x-bwf-access: session</code> (et non <code>public</code> ou <code>visitor</code>) pour qu’une session anonyme existe afin de lier le jeton CSRF.</p></div>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3><code>403 Forbidden</code> lors de la soumission</h3>\n" ++
      "<p>Inspectez le HTML rendu pour vérifier la présence de <code>&lt;input type=\"hidden\" name=\"_csrf\"&gt;</code>. S’il est absent, vérifiez que le <code>GET</code> qui affiche le formulaire utilise bien <code>x-bwf-access: session</code> ou <code>signed-in</code>.</p>\n" ++
      "<h3><code>422 Unprocessable Entity</code> avant l’exécution du contrôleur</h3>\n" ++
      "<p>Un champ requis dans <code>openapi.yaml</code> manque ou dépasse les bornes du schéma (ex. <code>maxLength</code>). Vérifiez que chaque attribut <code>name</code> correspond exactement au schéma. Pour afficher des messages par champ, consultez <a href=\"/fr/chapitres/validation\">Validation</a>.</p>"}}
  ]}

def validation_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"validation", Unit{}}, "Validation",
    "Validate domain rules in Bend, attach typed field errors to Form.State, render accessible 422 HTML/htmx responses, and handle database uniqueness conflicts.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF separates validation into three explicit layers so each rule lives where it can actually be enforced:</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Layer</th><th scope=\"col\">What it validates</th><th scope=\"col\">Failure response</th></tr></thead><tbody>\n" ++
      "<tr><td><strong>OpenAPI schema</strong> (router)</td><td>Required keys, basic types, lengths, enum values</td><td>Automatic <code>422</code> text/plain</td></tr>\n" ++
      "<tr><td><strong>Domain logic</strong> (Bend model/controller)</td><td>Whitespace-only text, reserved slugs/usernames, password rules, cross-field checks</td><td><code>422</code> HTML page or htmx fragment with field errors</td></tr>\n" ++
      "<tr><td><strong>PostgreSQL constraints</strong> (write)</td><td>Uniqueness under concurrency (email, username, slug)</td><td><code>409 Conflict</code> via <code>ON CONFLICT DO NOTHING</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"contract", "Declaring an HTML 422 Response", Html.Trusted{
      "<p>To re-render a form with inline field errors, declare a <code>422</code> response with <code>text/html</code>. Adding <code>x-bwf-htmx: true</code> also generates a fragment variant so htmx can swap only the form:</p>\n" ++
      "<pre><code data-language=\"yaml\">x-bwf-htmx: true\n" ++
      "responses:\n" ++
      "  '303': { $ref: '#/components/responses/Redirect' }\n" ++
      "  '422':\n" ++
      "    description: Submitted form with field validation errors\n" ++
      "    content:\n" ++
      "      text/html:\n" ++
      "        schema: { type: string }\n" ++
      "  '409': { $ref: '#/components/responses/409' }</code></pre>"}},
    Book.Section{"attaching", "Attaching Typed Field Errors", Html.Trusted{
      "<p>BWF generates field constructors for every OpenAPI form record (e.g. <code>Api.RegistrationFieldUsername{}</code>) and a helper <code>Api.error_&lt;Form&gt;</code>. Collect failures into a <code>Form.State&lt;Api.Registration&gt;</code> so the submitted input and all field messages travel together to the view:</p>\n" ++
      "<pre><code data-language=\"bend\">import Bwf.Form as Form\n" ++
      "\n" ++
      "import ./get.bend as Register\n" ++
      "\n" ++
      "error = Api.error_Registration(\n" ++
      "  Api.RegistrationFieldUsername{}, \"Enter a valid username\")\n" ++
      "state = Form.attach_failure(~Api.Registration, error, Form.State{input, []})\n" ++
      "form  = Register.registration_form(state)</code></pre>\n" ++
      "<p>Because field names are generated Bend constructors, renaming a form field in <code>openapi.yaml</code> immediately flags every validator that references it.</p>"}},
    Book.Section{"rendering", "Rendering Field Errors & Returning 422", Html.Trusted{
      "<p>Wrap your form HTML function with <code>Form.render</code>. BWF automatically matches each error to the control carrying the matching <code>name</code>, sets <code>aria-invalid=\"true\"</code>, links the message with <code>aria-describedby</code>, and preserves user input:</p>\n" ++
      "<pre><code data-language=\"bend\">def registration_form(state: Form.State&lt;Api.Registration&gt;) -&gt; Html.Html:\n" ++
      "  Form.render(~Api.Registration, state, registration_fields)</code></pre>\n" ++
      "<p>In the controller, return the fragment for htmx requests or the full page for classic POST requests:</p>\n" ++
      "<pre><code data-language=\"bend\">def rejected(fragment: Bool, form: Html.Html) -&gt; Api.RegisterResponse:\n" ++
      "  match fragment:\n" ++
      "    case True{}:  Api.Register422Fragment{form}\n" ++
      "    case False{}: Api.Register422{Register.registration_page(form)}</code></pre>\n" ++
      "<p>On an htmx <code>422</code> swap, BWF’s client script keeps any edits the user typed while the request was in flight and clears stale messages on fields that changed.</p>"}},
    Book.Section{"theme", "Customizing Error Markup & Placement", Html.Trusted{
      "<h3>Global default error renderer</h3>\n" ++
      "<p>Define an HTML renderer in <code>Config.bend</code> and register it with <code>Router.dispatch_with_form_theme</code> in <code>main.bend</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def field_error(message: String) -&gt; Html.Html:\n" ++
      "  &lt;span class=\"field-error\"&gt;{message}&lt;/span&gt;</code></pre>\n" ++
      "<h3>Explicit error slot per field</h3>\n" ++
      "<p>To control exact DOM placement for a specific field, mark its container with <code>data-bwf-field=\"true\"</code> and add a hidden placeholder carrying <code>data-bwf-field-error=\"true\"</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;div class=\"field\" data-bwf-field=\"true\"&gt;\n" ++
      "  &lt;label for=\"registration-password\"&gt;Password&lt;/label&gt;\n" ++
      "  &lt;input id=\"registration-password\" name=\"password\" type=\"password\" /&gt;\n" ++
      "  &lt;span data-bwf-field-error=\"true\" class=\"password-error\" hidden&gt;&lt;/span&gt;\n" ++
      "&lt;/div&gt;</code></pre>\n" ++
      "<p>When an error targets <code>password</code>, BWF populates that element and removes the <code>hidden</code> attribute.</p>"}},
    Book.Section{"conflicts", "Handling Concurrency Conflicts (409)", Html.Trusted{
      "<p>Never rely on a preflight <code>SELECT</code> alone to enforce uniqueness: two concurrent signups can both pass the check. Let PostgreSQL’s <code>UNIQUE</code> constraint decide atomically with <code>ON CONFLICT DO NOTHING RETURNING id</code>:</p>\n" ++
      "<pre><code data-language=\"typedsql\">inserted &lt;- sql \"\"\"\n" ++
      "  INSERT INTO users (username, email, password_hash)\n" ++
      "  VALUES (${username}, ${email}, ${hash})\n" ++
      "  ON CONFLICT DO NOTHING\n" ++
      "  RETURNING id\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Match <code>Done{None{}}</code> to return <code>409 Conflict</code> (or re-render the form with a conflict message) without triggering a database error.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Error message does not appear next to the input</h3>\n" ++
      "<p>Check that the input’s <code>name</code> attribute matches the OpenAPI field name exactly, and that the view wraps the form in <code>Form.render</code>. If using a custom slot, both <code>data-bwf-field=\"true\"</code> on the wrapper and <code>data-bwf-field-error=\"true\"</code> on the slot are required.</p>"}}
  ]}

def validation_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"validation", Unit{}}, "Validation",
    "Valider les règles métier en Bend, attacher des erreurs typées dans Form.State, renvoyer des réponses 422 accessibles (HTML/htmx) et gérer les conflits d’unicité SQL.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF découpe la validation en trois couches explicites, chacune placée là où la règle peut réellement être garantie :</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Couche</th><th scope=\"col\">Ce qu’elle vérifie</th><th scope=\"col\">Réponse en cas d’échec</th></tr></thead><tbody>\n" ++
      "<tr><td><strong>Schéma OpenAPI</strong> (routeur)</td><td>Champs requis, types de base, longueurs, enums</td><td><code>422</code> <code>text/plain</code> automatique</td></tr>\n" ++
      "<tr><td><strong>Logique métier</strong> (modèle/contrôleur Bend)</td><td>Chaînes blanches, slugs/pseudos réservés, règles mot de passe, cohérence entre champs</td><td><code>422</code> page HTML ou fragment htmx avec messages par champ</td></tr>\n" ++
      "<tr><td><strong>Contraintes PostgreSQL</strong> (écriture)</td><td>Unicité sous concurrence (email, pseudo, slug)</td><td><code>409 Conflict</code> via <code>ON CONFLICT DO NOTHING</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"contract", "Déclarer une réponse 422 HTML", Html.Trusted{
      "<p>Pour réafficher un formulaire avec ses erreurs de champ, déclarez une réponse <code>422</code> en <code>text/html</code>. Ajouter <code>x-bwf-htmx: true</code> génère aussi un constructeur de fragment pour ne remplacer que le formulaire :</p>\n" ++
      "<pre><code data-language=\"yaml\">x-bwf-htmx: true\n" ++
      "responses:\n" ++
      "  '303': { $ref: '#/components/responses/Redirect' }\n" ++
      "  '422':\n" ++
      "    description: Formulaire soumis avec ses erreurs de validation\n" ++
      "    content:\n" ++
      "      text/html:\n" ++
      "        schema: { type: string }\n" ++
      "  '409': { $ref: '#/components/responses/409' }</code></pre>"}},
    Book.Section{"attaching", "Attacher des erreurs de champ typées", Html.Trusted{
      "<p>BWF génère des constructeurs de champ pour chaque formulaire OpenAPI (ex. <code>Api.RegistrationFieldUsername{}</code>) ainsi que <code>Api.error_&lt;Form&gt;</code>. Regroupez les erreurs dans <code>Form.State&lt;Api.Registration&gt;</code> pour transmettre ensemble la saisie et les messages à la vue :</p>\n" ++
      "<pre><code data-language=\"bend\">import Bwf.Form as Form\n" ++
      "\n" ++
      "import ./get.bend as Register\n" ++
      "\n" ++
      "error = Api.error_Registration(\n" ++
      "  Api.RegistrationFieldUsername{}, \"Saisissez un nom d’utilisateur valide\")\n" ++
      "state = Form.attach_failure(~Api.Registration, error, Form.State{input, []})\n" ++
      "form  = Register.registration_form(state)</code></pre>\n" ++
      "<p>Comme les champs sont des constructeurs Bend générés, renommer un champ dans <code>openapi.yaml</code> signale immédiatement tous les validateurs à mettre à jour.</p>"}},
    Book.Section{"rendering", "Rendre les erreurs et renvoyer 422", Html.Trusted{
      "<p>Enveloppez la fonction HTML du formulaire avec <code>Form.render</code>. BWF associe automatiquement chaque erreur au champ portant le même <code>name</code>, ajoute <code>aria-invalid=\"true\"</code>, relie le message via <code>aria-describedby</code> et conserve les valeurs saisies :</p>\n" ++
      "<pre><code data-language=\"bend\">def registration_form(state: Form.State&lt;Api.Registration&gt;) -&gt; Html.Html:\n" ++
      "  Form.render(~Api.Registration, state, registration_fields)</code></pre>\n" ++
      "<p>Dans le contrôleur, renvoyez le fragment pour htmx ou la page complète pour un POST classique :</p>\n" ++
      "<pre><code data-language=\"bend\">def rejected(fragment: Bool, form: Html.Html) -&gt; Api.RegisterResponse:\n" ++
      "  match fragment:\n" ++
      "    case True{}:  Api.Register422Fragment{form}\n" ++
      "    case False{}: Api.Register422{Register.registration_page(form)}</code></pre>\n" ++
      "<p>Sur une réponse htmx <code>422</code>, le script client BWF préserve les modifications saisies pendant l’envoi et efface les messages obsolètes sur les champs modifiés.</p>"}},
    Book.Section{"theme", "Personnaliser le rendu et l’emplacement", Html.Trusted{
      "<h3>Rendu global par défaut</h3>\n" ++
      "<p>Définissez une fonction de rendu HTML dans <code>Config.bend</code> et passez-la à <code>Router.dispatch_with_form_theme</code> dans <code>main.bend</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def field_error(message: String) -&gt; Html.Html:\n" ++
      "  &lt;span class=\"field-error\"&gt;{message}&lt;/span&gt;</code></pre>\n" ++
      "<h3>Emplacement explicite pour un champ</h3>\n" ++
      "<p>Pour choisir l’emplacement exact d’un message dans le DOM, marquez le groupe avec <code>data-bwf-field=\"true\"</code> et ajoutez un emplacement caché portant <code>data-bwf-field-error=\"true\"</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;div class=\"field\" data-bwf-field=\"true\"&gt;\n" ++
      "  &lt;label for=\"registration-password\"&gt;Mot de passe&lt;/label&gt;\n" ++
      "  &lt;input id=\"registration-password\" name=\"password\" type=\"password\" /&gt;\n" ++
      "  &lt;span data-bwf-field-error=\"true\" class=\"password-error\" hidden&gt;&lt;/span&gt;\n" ++
      "&lt;/div&gt;</code></pre>\n" ++
      "<p>Lorsqu’une erreur vise <code>password</code>, BWF remplit cet élément et retire l’attribut <code>hidden</code>.</p>"}},
    Book.Section{"conflicts", "Gérer les conflits d’unicité (409)", Html.Trusted{
      "<p>Ne vous fiez jamais à un simple <code>SELECT</code> préalable pour vérifier l’unicité : deux inscriptions simultanées peuvent passer toutes les deux. Laissez la contrainte <code>UNIQUE</code> PostgreSQL trancher de façon atomique avec <code>ON CONFLICT DO NOTHING RETURNING id</code> :</p>\n" ++
      "<pre><code data-language=\"typedsql\">inserted &lt;- sql \"\"\"\n" ++
      "  INSERT INTO users (username, email, password_hash)\n" ++
      "  VALUES (${username}, ${email}, ${hash})\n" ++
      "  ON CONFLICT DO NOTHING\n" ++
      "  RETURNING id\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Associez <code>Done{None{}}</code> à une réponse <code>409 Conflict</code> (ou réaffichez le formulaire avec un message de conflit) sans déclencher d’erreur SQL.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Le message d’erreur n’apparaît pas près du champ</h3>\n" ++
      "<p>Vérifiez que l’attribut <code>name</code> de l’input correspond exactement au nom de propriété dans OpenAPI et que la vue utilise <code>Form.render</code>. Avec un emplacement personnalisé, les deux attributs <code>data-bwf-field=\"true\"</code> et <code>data-bwf-field-error=\"true\"</code> sont requis.</p>"}}
  ]}
