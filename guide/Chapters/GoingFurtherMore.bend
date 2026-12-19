import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def pagination_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"pagination", Unit{}}, "Pagination",
    "Keep page numbers and filters in typed GET URLs, detect next pages with LIMIT N+1 without COUNT(*), and preserve active filters across links.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF treats pagination and filtering as URL state declared in <code>openapi.yaml</code> rather than opaque controller state. Any filtered page can be bookmarked, reloaded, shared, or fetched as an htmx fragment.</p>\n" ++
      "<p>Rather than issuing an expensive <code>COUNT(*)</code> on every page load just to decide whether to render a “Next” link, BWF’s standard pattern fetches <code>page_size + 1</code> rows: if 11 rows come back for a 10-item page, render the first 10 and enable Next.</p>"}},
    Book.Section{"contract", "Declaring Bounded Page & Filter Parameters", Html.Trusted{
      "<p>Bound <code>page</code> in OpenAPI so invalid or huge offsets are rejected with <code>400</code> at the router boundary:</p>\n" ++
      "<pre><code data-language=\"yaml\">parameters:\n" ++
      "  - name: tag\n" ++
      "    in: query\n" ++
      "    schema: { type: string }\n" ++
      "  - name: page\n" ++
      "    in: query\n" ++
      "    schema: { type: integer, minimum: 0, maximum: 1000 }</code></pre>"}},
    Book.Section{"query", "Deterministic Ordering & LIMIT N+1", Html.Trusted{
      "<p>Always pair a timestamp sort with a unique tie-breaker column (<code>id DESC</code>) so rows sharing a timestamp never jump between pages:</p>\n" ++
      "<pre><code data-language=\"bend\">filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}</code></pre>\n" ++
      "<pre><code data-language=\"sql\">SELECT a.slug, a.title, a.description\n" ++
      "FROM articles a\n" ++
      "WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${filter_tag}::text])\n" ++
      "ORDER BY a.created_at DESC, a.id DESC\n" ++
      "LIMIT 11 OFFSET ${offset}::bigint</code></pre>\n" ++
      "<p>In the HTML view, render at most 10 items and show the Next link when <code>List.length(..., rows) &gt; 10n</code>.</p>\n" ++
      "<div class=\"note\"><p>For very deep or rapidly changing feeds where <code>OFFSET</code> slows down or shifts under concurrent inserts, switch the query parameter to a keyset cursor carrying the last row’s <code>(created_at, id)</code>.</p></div>"}},
    Book.Section{"links", "Preserving Active Filters in Page Links", Html.Trusted{
      "<p>Build Previous and Next links through your typed URL builder while carrying every active filter forward:</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;a href={url(\"/?tag={selected_tag}&amp;page={next_page}\")}\n" ++
      "   hx-boost=\"true\" hx-target=\"#article-feed\"\n" ++
      "   hx-swap=\"outerHTML\" hx-push-url=\"true\"&gt;Next&lt;/a&gt;</code></pre>\n" ++
      "<p>BWF checks required parameters and their types. When you add an optional filter, test that the next page keeps it.</p>"}}
  ]}

def pagination_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"pagination", Unit{}}, "Pagination",
    "Garder les pages et filtres dans des URL GET typées, détecter la page suivante avec LIMIT N+1 sans COUNT(*) et préserver les filtres dans les liens.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Dans BWF, la pagination et les filtres sont un état d’URL déclaré dans <code>openapi.yaml</code>. Toute page filtrée reste ainsi partageable, rechargeable et servie aussi bien en document complet qu’en fragment htmx.</p>\n" ++
      "<p>Au lieu d’exécuter un <code>COUNT(*)</code> coûteux à chaque requête uniquement pour savoir s’il existe une page suivante, le pattern recommandé demande <code>taille_page + 1</code> lignes : si 11 lignes reviennent pour une page de 10, on affiche les 10 premières et on active le lien « Suivant ».</p>"}},
    Book.Section{"contract", "Déclarer des paramètres bornés dans OpenAPI", Html.Trusted{
      "<p>Bornez <code>page</code> dans le contrat afin que le routeur rejette les valeurs invalides ou démesurées en <code>400</code> :</p>\n" ++
      "<pre><code data-language=\"yaml\">parameters:\n" ++
      "  - name: tag\n" ++
      "    in: query\n" ++
      "    schema: { type: string }\n" ++
      "  - name: page\n" ++
      "    in: query\n" ++
      "    schema: { type: integer, minimum: 0, maximum: 1000 }</code></pre>"}},
    Book.Section{"query", "Ordre déterministe et LIMIT N+1", Html.Trusted{
      "<p>Complétez toujours un tri par date avec une colonne unique (<code>id DESC</code>) pour éviter qu’un ex-æquo ne saute d’une page à l’autre :</p>\n" ++
      "<pre><code data-language=\"bend\">filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}</code></pre>\n" ++
      "<pre><code data-language=\"sql\">SELECT a.slug, a.title, a.description\n" ++
      "FROM articles a\n" ++
      "WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${filter_tag}::text])\n" ++
      "ORDER BY a.created_at DESC, a.id DESC\n" ++
      "LIMIT 11 OFFSET ${offset}::bigint</code></pre>\n" ++
      "<p>Dans la vue HTML, affichez au plus 10 cartes et n’affichez « Suivant » que si <code>List.length(..., rows) &gt; 10n</code>.</p>\n" ++
      "<div class=\"note\"><p>Pour des flux très profonds ou très dynamiques où <code>OFFSET</code> ralentit ou décale les lignes, remplacez le numéro de page par un curseur portant la paire <code>(created_at, id)</code> de la dernière ligne.</p></div>"}},
    Book.Section{"links", "Conserver les filtres dans les liens de pagination", Html.Trusted{
      "<p>Générez les liens Précédent et Suivant via le constructeur d’URL typé en propageant tous les filtres actifs :</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;a href={url(\"/?tag={selected_tag}&amp;page={next_page}\")}\n" ++
      "   hx-boost=\"true\" hx-target=\"#article-feed\"\n" ++
      "   hx-swap=\"outerHTML\" hx-push-url=\"true\"&gt;Suivant&lt;/a&gt;</code></pre>\n" ++
      "<p>BWF vérifie les paramètres obligatoires et leurs types. Après l’ajout d’un filtre facultatif, vérifiez que la page suivante le conserve.</p>"}}
  ]}

def i18n_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"traductions", Unit{}}, "Internationalization",
    "Compile Unicode MessageFormat 2 translation catalogs into type-checked Bend functions with CLDR plural rules and Accept-Language negotiation.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>Runtime string-key i18n systems fail silently when a key is misspelled, a translation is missing in one language, or a placeholder type changes. BWF compiles <code>.mf2.json</code> translation catalogs directly into Bend modules at build time.</p>\n" ++
      "<p>Every message becomes a typed Bend function taking a generated <code>Locale</code> value and typed parameters, and Unicode CLDR plural rules are compiled straight into Bend — identical on both native binaries and Bun, with zero runtime catalog parsing.</p>"}},
    Book.Section{"catalog", "Writing a MessageFormat 2 Catalog", Html.Trusted{
      "<p>Create <code>messages.mf2.json</code> next to your application entry point. The <code>default</code> locale defines the contract that every other locale must satisfy:</p>\n" ++
      "<pre><code data-language=\"json\">{\n" ++
      "  \"default\": \"en\",\n" ++
      "  \"locales\": {\n" ++
      "    \"en\": {\n" ++
      "      \"sign_in\": \"Sign in\",\n" ++
      "      \"article_count\": \".input {$count :integer}\\n.match $count\\n0 {{No articles}}\\none {{One article}}\\n* {{{$count} articles}}\"\n" ++
      "    },\n" ++
      "    \"fr\": {\n" ++
      "      \"sign_in\": \"Se connecter\",\n" ++
      "      \"article_count\": \".input {$count :integer}\\n.match $count\\n0 {{Aucun article}}\\none {{Un article}}\\n* {{{$count} articles}}\"\n" ++
      "    }\n" ++
      "  }\n" ++
      "}</code></pre>\n" ++
      "<ul>\n" ++
      "<li><code>:string</code> inputs compile to Bend <code>String</code>; <code>:integer</code> inputs compile to Bend <code>Nat</code>.</li>\n" ++
      "<li>Parameters are ordered alphabetically after the leading <code>locale</code> argument.</li>\n" ++
      "<li><code>.match</code> checks exact literals (like <code>0</code>) first, then Unicode CLDR plural categories (<code>one</code>, <code>few</code>, <code>many</code>, …), then the fallback <code>*</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"views", "Calling Translations in HTML Views", Html.Trusted{
      "<p>Import the functions generated from <code>messages.mf2.json</code> and pass the resolved <code>Locale</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "import ./Gen/Messages.bend as GenMessages\n" ++
      "\n" ++
      "def summary(+locale: GenMessages.Locale, count: Nat) -&gt; Html.Html:\n" ++
      "  &lt;p lang={GenMessages.locale_code(locale)}&gt;{GenMessages.article_count(locale, count)}&lt;/p&gt;</code></pre>\n" ++
      "<p>All translated strings receive normal HTML escaping when rendered.</p>"}},
    Book.Section{"negotiation", "Negotiating Locale from Accept-Language", Html.Trusted{
      "<p>Resolve the visitor’s preferred locale once in <code>main.bend</code> using <code>I18n.preferred</code>, and add <code>Vary: Accept-Language</code> to HTML responses so caches keep languages separate:</p>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/I18n.bend as I18n\n" ++
      "\n" ++
      "+language = Text.value_or(Http.header(request, \"Accept-Language\"), \"\")\n" ++
      "+locale   = I18n.preferred(~GenMessages.Locale, ~GenMessages.locale_from_code, GenMessages.default_locale(), language)</code></pre>\n" ++
      "<p><code>I18n.preferred</code> respects RFC quality weights and falls back from regional tags (e.g. <code>fr-CA</code> → <code>fr</code>) to the catalog default when no tag matches.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Build fails on a missing key or mismatched placeholder</h3>\n" ++
      "<p>Every locale in <code>locales</code> must define the exact same keys and the same <code>.input</code> variable names and types as the <code>default</code> locale. Run <code>bwf check</code> to verify.</p>\n" ++
      "<h3>Unsupported MessageFormat 2 syntax</h3>\n" ++
      "<p>BWF supports <code>:string</code>, <code>:integer</code>, exact matches, and single-selector CLDR plural rules. Date formatters, inline markup tags, and multi-variable selectors are rejected at build time.</p>"}}
  ]}

def i18n_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"traductions", Unit{}}, "Internationalisation",
    "Compiler des catalogues Unicode MessageFormat 2 en fonctions Bend typées avec règles de pluriel CLDR et négociation Accept-Language.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Les systèmes i18n dynamiques par chaînes échouent silencieusement lorsqu’une clé est mal orthographiée, qu’une traduction manque ou qu’un paramètre change de type. BWF compile directement les catalogues <code>.mf2.json</code> en modules Bend à la compilation.</p>\n" ++
      "<p>Chaque message devient une fonction Bend typée recevant la <code>Locale</code> générée et des arguments typés, avec les règles de pluriel Unicode CLDR compilées directement en Bend — identiques en binaire natif et sur Bun, sans lecture de fichier à l’exécution.</p>"}},
    Book.Section{"catalog", "Écrire un catalogue MessageFormat 2", Html.Trusted{
      "<p>Créez <code>messages.mf2.json</code> près du point d’entrée de votre application. La langue <code>default</code> définit le contrat que toutes les autres langues doivent respecter :</p>\n" ++
      "<pre><code data-language=\"json\">{\n" ++
      "  \"default\": \"en\",\n" ++
      "  \"locales\": {\n" ++
      "    \"en\": {\n" ++
      "      \"sign_in\": \"Sign in\",\n" ++
      "      \"article_count\": \".input {$count :integer}\\n.match $count\\n0 {{No articles}}\\none {{One article}}\\n* {{{$count} articles}}\"\n" ++
      "    },\n" ++
      "    \"fr\": {\n" ++
      "      \"sign_in\": \"Se connecter\",\n" ++
      "      \"article_count\": \".input {$count :integer}\\n.match $count\\n0 {{Aucun article}}\\none {{Un article}}\\n* {{{$count} articles}}\"\n" ++
      "    }\n" ++
      "  }\n" ++
      "}</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Les entrées <code>:string</code> deviennent <code>String</code> ; les entrées <code>:integer</code> deviennent <code>Nat</code>.</li>\n" ++
      "<li>Les paramètres suivent l’ordre alphabétique après le premier argument <code>locale</code>.</li>\n" ++
      "<li><code>.match</code> teste d’abord les valeurs exactes (ex. <code>0</code>), puis les catégories CLDR (<code>one</code>, <code>few</code>, <code>many</code>…), puis la branche par défaut <code>*</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"views", "Appeler les traductions dans une vue HTML", Html.Trusted{
      "<p>Importez les fonctions générées à partir de <code>messages.mf2.json</code> et passez la <code>Locale</code> résolue.</p>\n" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
      "import ./Gen/Messages.bend as GenMessages\n" ++
      "\n" ++
      "def summary(+locale: GenMessages.Locale, count: Nat) -&gt; Html.Html:\n" ++
      "  &lt;p lang={GenMessages.locale_code(locale)}&gt;{GenMessages.article_count(locale, count)}&lt;/p&gt;</code></pre>\n" ++
      "<p>Les chaînes traduites subissent l’échappement HTML habituel au rendu.</p>"}},
    Book.Section{"negotiation", "Négocier la langue depuis Accept-Language", Html.Trusted{
      "<p>Choisissez la langue préférée une fois dans <code>main.bend</code> via <code>I18n.preferred</code>, et ajoutez <code>Vary: Accept-Language</code> aux réponses HTML pour que les caches distinguent les langues :</p>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/I18n.bend as I18n\n" ++
      "\n" ++
      "+language = Text.value_or(Http.header(request, \"Accept-Language\"), \"\")\n" ++
      "+locale   = I18n.preferred(~GenMessages.Locale, ~GenMessages.locale_from_code, GenMessages.default_locale(), language)</code></pre>\n" ++
      "<p><code>I18n.preferred</code> respecte les poids de priorité HTTP et replie les tags régionaux (ex. <code>fr-CA</code> → <code>fr</code>) vers la langue par défaut si aucune ne correspond.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Le build échoue sur une clé ou un paramètre manquant</h3>\n" ++
      "<p>Chaque langue de <code>locales</code> doit reprendre exactement les clés, noms et types <code>.input</code> de la langue <code>default</code>. Vérifiez avec <code>bwf check</code>.</p>\n" ++
      "<h3>Syntaxe MessageFormat 2 non prise en charge</h3>\n" ++
      "<p>BWF prend en charge <code>:string</code>, <code>:integer</code>, les correspondances exactes et les pluriels CLDR sur un sélecteur. Les dates, le balisage et les sélections multiples sont refusés à la compilation.</p>"}}
  ]}

def testing_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"tests", Unit{}}, "Testing",
    "Verify contracts and SQL at compile time with bwf check, run focused unit and integration suites, and test permissions and live views end to end.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF pushes structural checks (broken links, mismatched route parameters, invalid SQL columns, missing translations) into the compiler so your test suite can focus on real behavior: business rules, persistence, authorization across two sessions, and browser interactions.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Layer</th><th scope=\"col\">Command</th><th scope=\"col\">What it proves</th></tr></thead><tbody>\n" ++
      "<tr><td><strong>Compile checks</strong></td><td><code>bwf check</code></td><td>OpenAPI routes &amp; <code>routes/</code> files, HTML links &amp; form controls, Typed SQL queries, i18n catalogs, and Bend types</td></tr>\n" ++
      "<tr><td><strong>Application</strong></td><td><code>bwf test</code></td><td>Runs <code>tests/main.bend</code>. The starter checks that the layout renders the page content.</td></tr>\n" ++
      "<tr><td><strong>Targeted suites</strong></td><td><code>tests/run-bend OpenApiTests urls</code></td><td>Fast isolated checks on URL builders, handlers, codecs, and SQL analysis</td></tr>\n" ++
      "<tr><td><strong>Framework integration (BWF checkout)</strong></td><td><code>scripts/bwf test</code></td><td>End-to-end HTTP transport, PostgreSQL writes, sessions, CSRF, and auth</td></tr>\n" ++
      "<tr><td><strong>Browser tests</strong></td><td>Playwright scripts under <code>tests/*_browser.js</code></td><td>htmx swaps, form error preservation, and Auto Refresh WebSocket morphing</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"check", "Fast Compile-Time Verification", Html.Trusted{
      "<p>Run <code>bwf check</code> for the full project, or target a single module during refactoring:</p>\n" ++
      "<pre><code data-language=\"shell\">bwf check\n" ++
      "bwf check --entry main.bend</code></pre>"}},
    Book.Section{"integration", "Running Integration Tests Against a Test Database", Html.Trusted{
      "<p>Point <code>DATABASE_URL</code> at a dedicated test database (never your development or production database), migrate it, and run the suite:</p>\n" ++
      "<pre><code data-language=\"shell\">export DATABASE_URL=\"postgres://localhost/bwf_test\"\n" ++
      "bwf migrate\n" ++
      "bwf test</code></pre>\n" ++
      "<p>From the BWF repository root, run individual framework suites with these commands.</p>\n" ++
      "<pre><code data-language=\"shell\">tests/run-bend OpenApiTests urls\n" ++
      "tests/run-bend OpenApiTests handlers</code></pre>"}},
    Book.Section{"checklist", "What to Assert in Application Tests", Html.Trusted{
      "<ul>\n" ++
      "<li><strong>Accepted &amp; rejected paths:</strong> test a successful save (<code>303</code>) and a username taken by another account (<code>422</code>). Check that the error appears on the username field and the profile stays unchanged.</li>\n" ++
      "<li><strong>Two-identity authorization:</strong> create a resource as user A, attempt to edit/delete as user B (with user B’s own cookie and CSRF token), and verify both the HTTP rejection and that the database row did not change.</li>\n" ++
      "<li><strong>Both htmx and direct HTTP:</strong> verify that every fragment route still returns a complete HTML document on direct navigation and reload.</li>\n" ++
      "</ul>"}}
  ]}

def testing_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"tests", Unit{}}, "Tests",
    "Vérifier contrats et SQL à la compilation avec bwf check, exécuter les suites ciblées et d’intégration, et tester permissions et vues temps réel de bout en bout.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF déplace les vérifications structurelles (liens cassés, paramètres de route incompatibles, colonnes SQL invalides, clés i18n manquantes) dans le compilateur afin que vos tests se concentrent sur le comportement réel : règles métier, persistance, autorisations à deux sessions et interactions navigateur.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Niveau</th><th scope=\"col\">Commande</th><th scope=\"col\">Ce qu’il prouve</th></tr></thead><tbody>\n" ++
      "<tr><td><strong>Compilation</strong></td><td><code>bwf check</code></td><td>Routes OpenAPI et fichiers <code>routes/</code>, liens HTML et champs de formulaires, requêtes Typed SQL, catalogues i18n et types Bend</td></tr>\n" ++
      "<tr><td><strong>Application</strong></td><td><code>bwf test</code></td><td>Exécute <code>tests/main.bend</code>. Le projet initial vérifie que le layout affiche le contenu de la page.</td></tr>\n" ++
      "<tr><td><strong>Suites ciblées</strong></td><td><code>tests/run-bend OpenApiTests urls</code></td><td>Vérifications rapides sur URL, handlers, codecs et analyse SQL</td></tr>\n" ++
      "<tr><td><strong>Intégration du framework (dépôt BWF)</strong></td><td><code>scripts/bwf test</code></td><td>Transport HTTP réel, écritures PostgreSQL, sessions, CSRF et authentification</td></tr>\n" ++
      "<tr><td><strong>Tests navigateur</strong></td><td>Scripts Playwright <code>tests/*_browser.js</code></td><td>Swaps htmx, conservation des saisies sur erreur 422 et WebSocket Auto Refresh</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"check", "Vérification rapide à la compilation", Html.Trusted{
      "<p>Lancez <code>bwf check</code> sur tout le projet ou ciblez un module précis pendant un refactoring :</p>\n" ++
      "<pre><code data-language=\"shell\">bwf check\n" ++
      "bwf check --entry main.bend</code></pre>"}},
    Book.Section{"integration", "Exécuter la suite d’intégration sur une base de test", Html.Trusted{
      "<p>Pointez <code>DATABASE_URL</code> vers une base de test dédiée (jamais votre base de dev ou de prod), appliquez les migrations et lancez la suite :</p>\n" ++
      "<pre><code data-language=\"shell\">export DATABASE_URL=\"postgres://localhost/bwf_test\"\n" ++
      "bwf migrate\n" ++
      "bwf test</code></pre>\n" ++
      "<p>Ces commandes lancent des suites ciblées depuis la racine du dépôt BWF.</p>\n" ++
      "<pre><code data-language=\"shell\">tests/run-bend OpenApiTests urls\n" ++
      "tests/run-bend OpenApiTests handlers</code></pre>"}},
    Book.Section{"checklist", "Quoi vérifier dans vos tests applicatifs", Html.Trusted{
      "<ul>\n" ++
      "<li><strong>Cas valides et refusés :</strong> testez un enregistrement réussi (<code>303</code>) et un nom déjà pris par un autre compte (<code>422</code>). Vérifiez que l’erreur apparaît sur le champ du nom et que le profil reste inchangé.</li>\n" ++
      "<li><strong>Autorisation à deux identités :</strong> créez une ressource avec le compte A, tentez de la modifier/supprimer avec le compte B (muni de son propre cookie et jeton CSRF) et vérifiez à la fois le refus HTTP et l’absence de modification en base.</li>\n" ++
      "<li><strong>htmx et navigation directe :</strong> vérifiez que chaque route de fragment renvoie toujours un document HTML complet sur un accès direct ou un rechargement.</li>\n" ++
      "</ul>"}}
  ]}
