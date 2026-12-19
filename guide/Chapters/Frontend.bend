import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def auto_refresh_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"auto-refresh", Unit{}}, "Auto Refresh",
    "Push live HTML updates to open browsers whenever PostgreSQL commits relevant changes, without writing client-side state synchronization.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>With Auto Refresh, <strong>PostgreSQL is your reactive state</strong>. Instead of duplicating query filters, permissions, and sort rules in client-side JavaScript event handlers, BWF replays your existing GET controller whenever a committed database transaction may have changed what a reader sees.</p>\n" ++
      "<p>Compared to polling, Auto Refresh reacts immediately to any PostgreSQL commit (including background jobs or other requests) with zero idle traffic. Compared to manual WebSocket event protocols, you never have to teach the browser how a row enters, leaves, or reorders a filtered list — the server renders fresh HTML and the client diffs the DOM with <code>morphdom</code> while preserving focused inputs and drafts.</p>"}},
    Book.Section{"lifecycle", "How It Works (End to End)", Html.Trusted{
      "<ol>\n" ++
      "<li><strong>Initial GET:</strong> the controller wraps its read/render in <code>Live.autoRefreshWith</code>, declaring which tables and predicate control refreshes. BWF stores the request, session identity, filter, and HTML fingerprint.</li>\n" ++
      "<li><strong>WebSocket attach:</strong> the browser script (<code>AutoRefresh.assets()</code>) connects to <code>/_bwf/live</code> and presents the subscription ID and fingerprint. If a watched table changed between the GET and attach, BWF runs a catch-up render.</li>\n" ++
      "<li><strong>PostgreSQL commit:</strong> triggers installed by <code>bwf migrate</code> record row changes into <code>bwf_runtime.change_notifications</code> inside the transaction and emit <code>NOTIFY</code> on commit (rolled-back transactions never fire).</li>\n" ++
      "<li><strong>Typed predicate check:</strong> BWF invokes your filter with typed before/after rows. If it returns <code>False{}</code>, the controller skips reloading and returns <code>*Unchanged{}</code>.</li>\n" ++
      "<li><strong>DOM patch:</strong> if the re-rendered HTML fingerprint changed, BWF pushes the new HTML over WebSocket and <code>morphdom</code> patches the DOM in place.</li>\n" ++
      "</ol>"}},
    Book.Section{"setup", "Enabling Auto Refresh", Html.Trusted{
      "<p>Three pieces wire Auto Refresh into an application:</p>\n" ++
      "<ol>\n" ++
      "<li>Start your server with <code>Server.serve_with_refresh</code> instead of <code>Server.serve</code>.</li>\n" ++
      "<li>Include <code>{@AutoRefresh.assets()}</code> in your shared layout’s <code>&lt;head&gt;</code>.</li>\n" ++
      "<li>Wrap the HTML branch of a GET controller in <code>Live.autoRefreshWith</code>:</li>\n" ++
      "</ol>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live\n" ++
      "import ../../../Gen/Types.bend as Gen\n" ++
      "\n" ++
      "Live.autoRefreshWith(\n" ++
      "  Gen.ArticleResponse&lt;Accept.Html{}&gt;,\n" ++
      "  article_filter(address, id),\n" ++
      "  Gen.ArticleUnchanged{},\n" ++
      "  load_view(viewer, Accept.Html{}, address))</code></pre>\n" ++
      "<p>Because Auto Refresh wraps only the HTML branch, your JSON API branch on the same route stays completely unaffected.</p>"}},
    Book.Section{"filters", "Typed Table Filters (Gen.watch_lists)", Html.Trusted{
      "<p>Start by watching the relevant tables and returning <code>True{}</code> for every batch:</p>\n" ++
      "<pre><code data-language=\"bend\">Gen.watch_lists(\n" ++
      "  [Gen.table.Article{}, Gen.table.ArticleComment{}],\n" ++
      "  _ =&gt; _ =&gt; True{})</code></pre>\n" ++
      "<p>When a table changes frequently and each viewer only sees a narrow slice, narrow the predicate. <code>Gen.watch_lists</code> passes one typed change list per declared table, in declaration order:</p>\n" ++
      "<pre><code data-language=\"bend\">def has_insert(comments: Gen.change_list(Gen.table.ArticleComment{})) -&gt; Bool:\n" ++
      "  match comments:\n" ++
      "    case Nil{}: False{}\n" ++
      "    case Refresh.Insert{_} &lt;&gt; _: True{}\n" ++
      "    case _ &lt;&gt; rest: has_insert(rest)\n" ++
      "\n" ++
      "def should_refresh(articles: Gen.change_list(Gen.table.Article{}),\n" ++
      "                   comments: Gen.change_list(Gen.table.ArticleComment{})) -&gt; Bool:\n" ++
      "  match articles:\n" ++
      "    case Nil{}: has_insert(comments)\n" ++
      "    case _:     True{}\n" ++
      "\n" ++
      "def filter() -&gt; Refresh.Filter:\n" ++
      "  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{}], should_refresh)</code></pre>\n" ++
      "<h3>Checking both old and new rows on UPDATE</h3>\n" ++
      "<p>PostgreSQL captures the new row on <code>INSERT</code>, the old row on <code>DELETE</code>, and both versions (<code>Refresh.Update{old, new}</code>) on <code>UPDATE</code>. Use <code>Gen.any_change</code> so a row that moves <em>out</em> of a view (e.g. a comment moved from article A to article B) refreshes both A and B while leaving C untouched:</p>\n" ++
      "<pre><code data-language=\"bend\">Gen.any_change(~Gen.table.ArticleComment{}, ~Gen.ArticleId, ~comment_matches, article_id, comments)</code></pre>\n" ++
      "<h3>Which changes refresh Journal?</h3>\n" ++
      "<ul>\n" ++
      "<li>Only the signed-in reader’s Following feed watches changes to their follows. A tag filter checks both versions of an article. The full page also watches changes to other tags for the popular tags sidebar. Pagination fragments only show the feed.</li>\n" ++
      "<li>When an article changes authors, both authors’ profile feeds refresh. Only a follow between the reader and the displayed profile affects the follow button in the header.</li>\n" ++
      "<li>Publishing an article alone leaves the Favorites tab unchanged. A favorite from another reader can change the count on a card, so both tabs watch favorites.</li>\n" ++
      "</ul>\n" ++
      "<div class=\"note\"><p>A false negative leaves a reader with stale HTML. When writing custom predicates, always consider rows entering the filter, rows leaving it, and changes affecting totals or sort order. Use <code>Gen.watch</code> when cross-table ordering within a batch matters.</p></div>"}},
    Book.Section{"fragments", "Live htmx Fragments", Html.Trusted{
      "<p>A page and its htmx fragments share the single <code>/_bwf/live</code> WebSocket connection per tab, each with its own independent subscription:</p>\n" ++
      "<ul>\n" ++
      "<li>Give the fragment a single stable root container (e.g. <code>&lt;div id=\"article-feed\"&gt;...&lt;/div&gt;</code>) for <code>outerHTML</code> swaps, or a stable target ID for <code>innerHTML</code> swaps.</li>\n" ++
      "<li>Serve the fragment from a tracked <code>GET</code> action (never from a <code>POST</code> mutation). When a user clicks a <code>POST</code> button like Favorite, the mutation updates PostgreSQL and Auto Refresh replays the tracked <code>GET</code>.</li>\n" ++
      "<li>Navigating to page 2 replaces the fragment’s previous subscription; removing the container from the DOM cancels it automatically.</li>\n" ++
      "</ul>"}},
    Book.Section{"recovery", "Fallback, Reconnect & Deployment Notes", Html.Trusted{
      "<ul>\n" ++
      "<li><strong>Automatic full refresh:</strong> BWF falls back to rerunning the GET if a notification batch exceeds 64 KiB, a reference expires (&gt; 30s), or a table-wide statement like <code>TRUNCATE</code> runs.</li>\n" ++
      "<li><strong>Reconnect catch-up:</strong> after a brief disconnect, the browser re-attaches with its last fingerprint so missed commits are re-rendered. An expired subscription triggers a clean page reload.</li>\n" ++
      "<li><strong>Reverse proxy &amp; stickiness:</strong> subscriptions live in server process memory — route the initial GET and the <code>/_bwf/live</code> WebSocket upgrade to the same instance, and set <code>BWF_PUBLIC_ORIGIN</code> to your exact HTTPS origin.</li>\n" ++
      "</ul>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Page loads fine, but live updates never arrive</h3>\n" ++
      "<ol>\n" ++
      "<li>Open DevTools → Network → WS and confirm <code>/_bwf/live</code> connected with status <code>101</code>.</li>\n" ++
      "<li>Behind a reverse proxy, verify WebSocket upgrade headers are forwarded and <code>BWF_PUBLIC_ORIGIN</code> matches the browser origin.</li>\n" ++
      "<li>Verify triggers are installed on your database:</li>\n" ++
      "</ol>\n" ++
      "<pre><code data-language=\"sql\">SELECT tgrelid::regclass FROM pg_trigger WHERE tgname = 'bwf_table_changed';</code></pre>"}}
  ]}

def auto_refresh_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"auto-refresh", Unit{}}, "Auto Refresh",
    "Mettre à jour automatiquement le HTML des onglets ouverts dès que PostgreSQL valide une écriture pertinente, sans synchronisation d’état côté client.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Avec Auto Refresh, <strong>PostgreSQL est votre état réactif</strong>. Au lieu de dupliquer les filtres, les droits et l’ordre de tri en JavaScript côté client, BWF rejoue votre contrôleur GET existant dès qu’une transaction validée est susceptible de modifier ce que voit un lecteur.</p>\n" ++
      "<p>Par rapport au polling, Auto Refresh réagit immédiatement à chaque commit PostgreSQL (y compris depuis une tâche de fond) sans trafic à vide. Par rapport à des événements WebSocket manuels, vous n’avez jamais à expliquer au navigateur comment une ligne entre, sort ou change de place dans une liste filtrée : le serveur rend le nouveau HTML et le client met à jour le DOM avec <code>morphdom</code> en préservant les saisies en cours.</p>"}},
    Book.Section{"lifecycle", "Fonctionnement de bout en bout", Html.Trusted{
      "<ol>\n" ++
      "<li><strong>Premier GET :</strong> le contrôleur enveloppe sa lecture et son rendu dans <code>Live.autoRefreshWith</code> en déclarant les tables et le prédicat à surveiller. BWF mémorise la requête, l’identité de session, le filtre et l’empreinte du HTML.</li>\n" ++
      "<li><strong>Rattachement WebSocket :</strong> le script client (<code>AutoRefresh.assets()</code>) se connecte à <code>/_bwf/live</code> avec l’identifiant d’abonnement et l’empreinte. Si une table a changé entre le GET et la connexion, BWF effectue un rendu de rattrapage.</li>\n" ++
      "<li><strong>Commit PostgreSQL :</strong> les triggers installés par <code>bwf migrate</code> enregistrent les lignes modifiées dans <code>bwf_runtime.change_notifications</code> au sein de la transaction et émettent <code>NOTIFY</code> au commit (un rollback ne déclenche rien).</li>\n" ++
      "<li><strong>Évaluation du prédicat typé :</strong> BWF appelle votre filtre avec les lignes avant/après typées. S’il renvoie <code>False{}</code>, le contrôleur évite toute relecture et renvoie <code>*Unchanged{}</code>.</li>\n" ++
      "<li><strong>Patch DOM :</strong> si l’empreinte du nouveau HTML a changé, BWF l’envoie sur la WebSocket et <code>morphdom</code> met à jour le DOM sur place.</li>\n" ++
      "</ol>"}},
    Book.Section{"setup", "Activer Auto Refresh", Html.Trusted{
      "<p>Trois éléments activent Auto Refresh dans une application :</p>\n" ++
      "<ol>\n" ++
      "<li>Démarrer le serveur avec <code>Server.serve_with_refresh</code> au lieu de <code>Server.serve</code>.</li>\n" ++
      "<li>Inclure <code>{@AutoRefresh.assets()}</code> dans le <code>&lt;head&gt;</code> du layout commun.</li>\n" ++
      "<li>Envelopper la branche HTML du contrôleur GET avec <code>Live.autoRefreshWith</code> :</li>\n" ++
      "</ol>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live\n" ++
      "import ../../../Gen/Types.bend as Gen\n" ++
      "\n" ++
      "Live.autoRefreshWith(\n" ++
      "  Gen.ArticleResponse&lt;Accept.Html{}&gt;,\n" ++
      "  article_filter(address, id),\n" ++
      "  Gen.ArticleUnchanged{},\n" ++
      "  load_view(viewer, Accept.Html{}, address))</code></pre>\n" ++
      "<p>Comme seule la branche HTML est enveloppée, la branche JSON d’une même route reste totalement indépendante.</p>"}},
    Book.Section{"filters", "Filtres typés sur les tables (Gen.watch_lists)", Html.Trusted{
      "<p>Commencez par déclarer les tables concernées en acceptant chaque lot :</p>\n" ++
      "<pre><code data-language=\"bend\">Gen.watch_lists(\n" ++
      "  [Gen.table.Article{}, Gen.table.ArticleComment{}],\n" ++
      "  _ =&gt; _ =&gt; True{})</code></pre>\n" ++
      "<p>Quand une table change souvent et que chaque lecteur n’en voit qu’une fraction, affinez le prédicat. <code>Gen.watch_lists</code> transmet une liste typée de changements par table, dans l’ordre de déclaration :</p>\n" ++
      "<pre><code data-language=\"bend\">def has_insert(comments: Gen.change_list(Gen.table.ArticleComment{})) -&gt; Bool:\n" ++
      "  match comments:\n" ++
      "    case Nil{}: False{}\n" ++
      "    case Refresh.Insert{_} &lt;&gt; _: True{}\n" ++
      "    case _ &lt;&gt; rest: has_insert(rest)\n" ++
      "\n" ++
      "def should_refresh(articles: Gen.change_list(Gen.table.Article{}),\n" ++
      "                   comments: Gen.change_list(Gen.table.ArticleComment{})) -&gt; Bool:\n" ++
      "  match articles:\n" ++
      "    case Nil{}: has_insert(comments)\n" ++
      "    case _:     True{}\n" ++
      "\n" ++
      "def filter() -&gt; Refresh.Filter:\n" ++
      "  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{}], should_refresh)</code></pre>\n" ++
      "<h3>Inspecter l’ancienne et la nouvelle ligne sur UPDATE</h3>\n" ++
      "<p>PostgreSQL fournit la nouvelle ligne sur <code>INSERT</code>, l’ancienne sur <code>DELETE</code> et les deux versions (<code>Refresh.Update{old, new}</code>) sur <code>UPDATE</code>. Utilisez <code>Gen.any_change</code> afin qu’une ligne qui <em>quitte</em> une vue (ex. un commentaire déplacé de l’article A vers B) rafraîchisse A et B sans toucher C :</p>\n" ++
      "<pre><code data-language=\"bend\">Gen.any_change(~Gen.table.ArticleComment{}, ~Gen.ArticleId, ~comment_matches, article_id, comments)</code></pre>\n" ++
      "<h3>Quels changements rafraîchissent Journal ?</h3>\n" ++
      "<ul>\n" ++
      "<li>Seul le fil « Following » du lecteur connecté surveille ses abonnements. Le filtre par tag vérifie les deux versions de l’article. La page complète surveille aussi les changements des autres tags pour recalculer les tags populaires. Les fragments de pagination affichent uniquement le fil.</li>\n" ++
      "<li>Quand un article change d’auteur, les profils des deux auteurs se rafraîchissent. Seul un abonnement entre le lecteur et le profil affiché peut modifier le bouton de l’en-tête.</li>\n" ++
      "<li>La publication d’un article seule laisse l’onglet des favoris inchangé. Le favori d’un autre lecteur peut modifier le compteur d’une carte. Les deux onglets surveillent donc les favoris.</li>\n" ++
      "</ul>\n" ++
      "<div class=\"note\"><p>Un faux négatif laisse un lecteur avec un HTML périmé. Pensez toujours aux lignes qui entrent dans la sélection, celles qui en sortent et celles qui changent un compteur ou un ordre de tri. Utilisez <code>Gen.watch</code> si l’ordre inter-tables au sein du lot importe.</p></div>"}},
    Book.Section{"fragments", "Fragments htmx en direct", Html.Trusted{
      "<p>Une page et ses fragments htmx partagent l’unique connexion WebSocket <code>/_bwf/live</code> de l’onglet, chacun avec son propre abonnement :</p>\n" ++
      "<ul>\n" ++
      "<li>Donnez au fragment un conteneur racine unique à identifiant stable (ex. <code>&lt;div id=\"article-feed\"&gt;...&lt;/div&gt;</code>) pour <code>outerHTML</code>, ou un identifiant stable sur la cible pour <code>innerHTML</code>.</li>\n" ++
      "<li>Servez toujours le fragment depuis un <code>GET</code> suivi (jamais depuis une mutation <code>POST</code>). Lors d’un clic POST (ex. Favori), l’écriture met à jour PostgreSQL et Auto Refresh rejoue le <code>GET</code> abonné.</li>\n" ++
      "<li>Une pagination remplace l’abonnement précédent du fragment ; la suppression du conteneur du DOM annule automatiquement son abonnement.</li>\n" ++
      "</ul>"}},
    Book.Section{"recovery", "Reprise sur erreur, reconnexion et déploiement", Html.Trusted{
      "<ul>\n" ++
      "<li><strong>Relecture automatique :</strong> BWF recalcule le rendu si un lot dépasse 64 Kio, si une référence expire (&gt; 30 s) ou lors d’une instruction globale comme <code>TRUNCATE</code>.</li>\n" ++
      "<li><strong>Rattrapage après coupure :</strong> à la reconnexion, le navigateur renvoie sa dernière empreinte pour rejouer le GET si nécessaire. Un abonnement expiré recharge proprement la page.</li>\n" ++
      "<li><strong>Reverse proxy et affinité :</strong> les abonnements résident en mémoire serveur ; acheminez le GET initial et l’upgrade WebSocket <code>/_bwf/live</code> vers la même instance, et configurez <code>BWF_PUBLIC_ORIGIN</code> avec l’origine HTTPS exacte.</li>\n" ++
      "</ul>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>La page s’affiche mais les mises à jour n’arrivent pas</h3>\n" ++
      "<ol>\n" ++
      "<li>Dans DevTools → Réseau → WS, vérifiez que <code>/_bwf/live</code> répond avec le statut <code>101</code>.</li>\n" ++
      "<li>Derrière un proxy, vérifiez la transmission de l’upgrade WebSocket et la valeur exacte de <code>BWF_PUBLIC_ORIGIN</code>.</li>\n" ++
      "<li>Vérifiez la présence des triggers sur vos tables :</li>\n" ++
      "</ol>\n" ++
      "<pre><code data-language=\"sql\">SELECT tgrelid::regclass FROM pg_trigger WHERE tgname = 'bwf_table_changed';</code></pre>"}}
  ]}

def htmx_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"htmx", Unit{}}, "htmx",
    "Add partial page updates, live search, and boosted navigation while keeping ordinary shareable URLs and full-page fallbacks.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF integrates htmx around progressive enhancement: every URL remains a valid full HTML page for direct visits, reloads, and bookmarks, while htmx interactions ask the same controller to return only the updated HTML fragment.</p>\n" ++
      "<p>Because BWF compiles <code>url(\"...\")</code> inside <code>hx-get</code>, <code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code>, and <code>hx-delete</code>, htmx attributes get the exact same compile-time route and parameter checking as ordinary links and forms.</p>"}},
    Book.Section{"setup", "Loading htmx & Enabling x-bwf-htmx", Html.Trusted{
      "<p>1. Load the bundled local htmx client in your layout’s <code>&lt;head&gt;</code> and set <code>hx-boost=\"true\"</code> on the layout root <code>&lt;html&gt;</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/Htmx.bend as Htmx\n" ++
      "\n" ++
      "&lt;html hx-boost=\"true\"&gt;\n&lt;head&gt;\n" ++
      "  {@Htmx.assets()}\n" ++
      "&lt;/head&gt;\n" ++
      "&lt;body&gt;{body}&lt;/body&gt;\n&lt;/html&gt;</code></pre>\n" ++
      "<p>2. Mark operations that serve partial fragments with <code>x-bwf-htmx: true</code> in <code>openapi.yaml</code>:</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  securitySchemes:\n" ++
      "    Session: {type: apiKey, in: cookie, name: bwf_session}\n" ++
      "paths:\n" ++
      "  /:\n" ++
      "    get:\n" ++
      "      operationId: home\n" ++
      "      x-bwf-htmx: true\n" ++
      "      security: [{Session: []}, {}]</code></pre>"}},
    Book.Section{"fragments", "Returning Pages vs Fragments", Html.Trusted{
      "<p>For an ordinary route with <code>x-bwf-htmx: true</code>, BWF passes <code>fragment: Bool</code> to your action and generates both a full-page constructor (<code>Gen.Home200</code>) and a fragment constructor (<code>Gen.Home200Fragment</code>):</p>\n" ++
      "<pre><code data-language=\"typedsql\">def feed_response(source: Feed.Source, fragment: Bool, rows: List&lt;&amp;2, Gen.ArticleSummary&gt;, signed: Bool, label: String, page: U32) -&gt; Action.Task&lt;Gen.HomeResponse, Gen.HomeResponse&gt;:\n" ++
      "  match fragment:\n" ++
      "    case True{}:\n" ++
      "      do Action.Task&lt;Gen.HomeResponse, Gen.HomeResponse&gt;:\n" ++
      "        return Gen.Home200Fragment{Feed.list(source, rows, signed, page)}\n" ++
      "    case False{}:\n" ++
      "      do Action.Task&lt;Gen.HomeResponse, Gen.HomeResponse&gt;:\n" ++
      "        tags &lt;- sql \"\"\"\n" ++
      "          SELECT COALESCE(tag, '')\n" ++
      "          FROM articles\n" ++
      "          CROSS JOIN LATERAL unnest(tags) AS tag\n" ++
      "          WHERE tag &lt;&gt; ''\n" ++
      "          GROUP BY tag\n" ++
      "          ORDER BY count(*) DESC, tag\n" ++
      "          LIMIT 40\n" ++
      "        \"\"\"\n" ++
      "        return Gen.Home200{home_page(source, rows, tags, signed, label, page)}</code></pre>\n" ++
      "<p>BWF computes <code>fragment</code> automatically from htmx request headers:</p>\n" ++
      "<ul>\n" ++
      "<li>Direct visit, browser reload, history restore (<code>HX-History-Restore-Request: true</code>), or a boosted link targeting default <code>body</code> → <code>False{}</code> (full page with layout).</li>\n" ++
      "<li>Targeted htmx request (<code>HX-Request: true</code> with an explicit <code>HX-Target</code>) → <code>True{}</code> (fragment only, still CSRF-protected).</li>\n" ++
      "<li>BWF automatically sets <code>Vary: HX-Request, HX-History-Restore-Request, HX-Boosted, HX-Target</code> so caches never mix pages and fragments.</li>\n" ++
      "</ul>"}},
    Book.Section{"patterns", "Common htmx Patterns in HTML", Html.Trusted{
      "<h3>Partial pagination with URL history</h3>\n" ++
      "<pre><code data-language=\"bend\">&lt;a href={page_url}\n" ++
      "   hx-boost=\"true\"\n" ++
      "   hx-target=\"#article-feed\"\n" ++
      "   hx-swap=\"outerHTML\"\n" ++
      "   hx-push-url=\"true\"&gt;Next&lt;/a&gt;</code></pre>\n" ++
      "<h3>Debounced live search</h3>\n" ++
      "<pre><code data-language=\"bend\">&lt;form method=\"get\" action={url(\"/browse\")}\n" ++
      "      hx-get={url(\"/browse\")}\n" ++
      "      hx-trigger=\"input delay:300ms, submit\"\n" ++
      "      hx-target=\"#results\"\n" ++
      "      hx-swap=\"outerHTML\"\n" ++
      "      hx-push-url=\"true\"&gt;\n" ++
      "  &lt;input name=\"q\" type=\"search\" /&gt;\n" ++
      "&lt;/form&gt;</code></pre>\n" ++
      "<h3>Load a form independently</h3>\n" ++
      "<p>If a form only needs a path parameter and a signed-in user, give it its own GET. The article page can load the form with htmx. This costs one extra request when the page opens. Each check then avoids the queries that load the article and its comments.</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;div id={\"comment-slot-\" ++ Gen.encode_ArticleSlug(slug)} hx-preserve=\"true\"&gt;\n  &lt;a\n    href={url(\"/article/{slug}/comments\")}\n    hx-get={url(\"/article/{slug}/comments\")}\n    hx-trigger=\"load\"\n    hx-select=\"#comment-form\"\n    hx-swap=\"outerHTML ignoreTitle:true\"\n    hx-push-url=\"false\"\n  &gt;Write a comment&lt;/a&gt;\n&lt;/div&gt;</code></pre>\n" ++
      "<p>The link works without JavaScript. With htmx, <code>load</code> fetches the page and <code>hx-select</code> picks out its form. Give the surrounding element a stable ID for each article. With <code>hx-preserve</code>, Auto Refresh keeps the draft and focus when the list changes.</p>\n" ++
      "<h3>Mutation + Auto Refresh (204) &amp; clearing inputs</h3>\n" ++
      "<p>When an htmx POST updates PostgreSQL and Auto Refresh redraws the page, return <code>204 No Content</code> with <code>hx-swap=\"none\"</code> and <code>hx-push-url=\"false\"</code>. Add <code>data-bwf-clear-on-204=\"body\"</code> to a form to clear the <code>body</code> textarea after a <code>204</code> only if the user has not already started typing a new draft:</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;form id=\"comment-form\" method=\"post\" action={url(\"/article/{slug}/comments\")}\n" ++
      "      hx-swap=\"none\" hx-push-url=\"false\"\n" ++
      "      data-bwf-clear-on-204=\"body\"&gt;\n" ++
      "  &lt;textarea name=\"body\" required&gt;&lt;/textarea&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Post comment&lt;/button&gt;\n" ++
      "&lt;/form&gt;</code></pre>\n" ++
      "<h3>Typed HTTP DELETE buttons (<code>hx-delete</code>)</h3>\n" ++
      "<p>Use <code>hx-delete={url(\"...\")}</code> on a plain button to invoke a real <code>DELETE</code> route declared in <code>openapi.yaml</code> (for example <code>routes/article/_slug/favorite/delete.bend</code>). BWF checks the path and captures at build time and automatically sends the session CSRF token:</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;button type=\"button\"\n" ++
      "        hx-delete={url(\"/article/{slug}/favorite\")}\n" ++
      "        hx-swap=\"none\" hx-push-url=\"false\"&gt;Remove favorite&lt;/button&gt;</code></pre>"}},
    Book.Section{"validation", "Check a group of fields", Html.Trusted{
      "<pre><code data-language=\"html\">&lt;button type=\"button\" hx-post={url(\"/register\")}\n" ++
      "        hx-headers='{\"BWF-Validate\":\"username,email\"}'\n" ++
      "        hx-select=\"#username-feedback, #email-feedback\"\n" ++
      "        hx-target=\"#identity-feedback\" hx-sync=\"this:replace\"&gt;\n" ++
      "  Check username and email\n" ++
      "&lt;/button&gt;\n" ++
      "&lt;div id=\"identity-feedback\" aria-live=\"polite\"&gt;\n" ++
      "  &lt;div id=\"username-feedback\"&gt;{username_message}&lt;/div&gt;\n" ++
      "  &lt;div id=\"email-feedback\"&gt;{email_message}&lt;/div&gt;\n" ++
      "&lt;/div&gt;</code></pre>\n" ++
      "<p>Place this button inside the <a href=\"/chapitres/formulaires#introduction\">registration form</a> and enable <a href=\"/chapitres/validation#contract\">live validation</a>.</p>\n" ++
      "<p>BSX checks that the POST destination matches the form and adds <code>hx-params=\"username,email\"</code>. The password stays in the browser. BWF sends the CSRF token in <code>X-CSRF-Token</code>.</p>\n" ++
      "<p>In this variant, group the two messages in a single target. Use each ID once. <code>hx-select</code> extracts both messages from the returned form. BWF ignores the response if either value has changed. Keep the header on the button so normal submission can run the action.</p>"}},
    Book.Section{"redirects", "Redirects Over htmx", Html.Trusted{
      "<p>When a <code>303</code> redirect (such as a login redirect or post-create redirect) is returned to a fragment request, BWF automatically converts it into HTTP <code>200</code> with <code>HX-Location: &lt;url&gt;</code> so HTMX loads the destination into the page body.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Inspecting both representations with curl</h3>\n" ++
      "<pre><code data-language=\"shell\">curl -i 'http://127.0.0.1:18088/?page=1'\n" ++
      "curl -i -H 'HX-Request: true' -H 'HX-Target: article-feed' 'http://127.0.0.1:18088/?page=1'</code></pre>\n" ++
      "<p>The first response contains <code>&lt;html&gt;</code>; the second starts directly with <code>&lt;div id=\"article-feed\"&gt;</code>.</p>"}}
  ]}

def htmx_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"htmx", Unit{}}, "htmx",
    "Mettre à jour des zones de page, faire de la recherche en direct et booster la navigation tout en gardant des URL partageables et un fonctionnement sans JS.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF intègre htmx selon le principe d’amélioration progressive : chaque URL reste une page HTML complète valide en accès direct, rechargement ou favori, tandis que les clics htmx demandent au même contrôleur de renvoyer uniquement le fragment mis à jour.</p>\n" ++
      "<p>Comme BWF vérifie <code>url(\"...\")</code> dans <code>hx-get</code>, <code>hx-post</code>, <code>hx-put</code>, <code>hx-patch</code> et <code>hx-delete</code>, vos attributs htmx bénéficient du même typage à la compilation que les liens et formulaires classiques.</p>"}},
    Book.Section{"setup", "Charger htmx et activer x-bwf-htmx", Html.Trusted{
      "<p>1. Chargez le client htmx local dans le <code>&lt;head&gt;</code> de votre layout et placez <code>hx-boost=\"true\"</code> sur sa racine <code>&lt;html&gt;</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/Htmx.bend as Htmx\n" ++
      "\n" ++
      "&lt;html hx-boost=\"true\"&gt;\n&lt;head&gt;\n" ++
      "  {@Htmx.assets()}\n" ++
      "&lt;/head&gt;\n" ++
      "&lt;body&gt;{body}&lt;/body&gt;\n&lt;/html&gt;</code></pre>\n" ++
      "<p>2. Marquez les opérations capables de servir des fragments avec <code>x-bwf-htmx: true</code> dans <code>openapi.yaml</code> :</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  securitySchemes:\n" ++
      "    Session: {type: apiKey, in: cookie, name: bwf_session}\n" ++
      "paths:\n" ++
      "  /:\n" ++
      "    get:\n" ++
      "      operationId: home\n" ++
      "      x-bwf-htmx: true\n" ++
      "      security: [{Session: []}, {}]</code></pre>"}},
    Book.Section{"fragments", "Renvoyer une page complète ou un fragment", Html.Trusted{
      "<p>Sur une route ordinaire avec <code>x-bwf-htmx: true</code>, BWF transmet <code>fragment: Bool</code> à votre action et génère à la fois le constructeur de page (<code>Gen.Home200</code>) et le constructeur de fragment (<code>Gen.Home200Fragment</code>) :</p>\n" ++
      "<pre><code data-language=\"typedsql\">def feed_response(source: Feed.Source, fragment: Bool, rows: List&lt;&amp;2, Gen.ArticleSummary&gt;, signed: Bool, label: String, page: U32) -&gt; Action.Task&lt;Gen.HomeResponse, Gen.HomeResponse&gt;:\n" ++
      "  match fragment:\n" ++
      "    case True{}:\n" ++
      "      do Action.Task&lt;Gen.HomeResponse, Gen.HomeResponse&gt;:\n" ++
      "        return Gen.Home200Fragment{Feed.list(source, rows, signed, page)}\n" ++
      "    case False{}:\n" ++
      "      do Action.Task&lt;Gen.HomeResponse, Gen.HomeResponse&gt;:\n" ++
      "        tags &lt;- sql \"\"\"\n" ++
      "          SELECT COALESCE(tag, '')\n" ++
      "          FROM articles\n" ++
      "          CROSS JOIN LATERAL unnest(tags) AS tag\n" ++
      "          WHERE tag &lt;&gt; ''\n" ++
      "          GROUP BY tag\n" ++
      "          ORDER BY count(*) DESC, tag\n" ++
      "          LIMIT 40\n" ++
      "        \"\"\"\n" ++
      "        return Gen.Home200{home_page(source, rows, tags, signed, label, page)}</code></pre>\n" ++
      "<p>BWF calcule <code>fragment</code> automatiquement à partir des en-têtes htmx :</p>\n" ++
      "<ul>\n" ++
      "<li>Visite directe, rechargement, restauration d’historique (<code>HX-History-Restore-Request: true</code>) ou lien boosté ciblant <code>body</code> par défaut → <code>False{}</code> (page complète avec layout).</li>\n" ++
      "<li>Requête htmx ciblée (<code>HX-Request: true</code> avec un <code>HX-Target</code> explicite) → <code>True{}</code> (fragment seul, toujours protégé CSRF).</li>\n" ++
      "<li>BWF ajoute automatiquement <code>Vary: HX-Request, HX-History-Restore-Request, HX-Boosted, HX-Target</code> pour éviter toute collision de cache.</li>\n" ++
      "</ul>"}},
    Book.Section{"patterns", "Patterns htmx courants en HTML", Html.Trusted{
      "<h3>Pagination partielle avec historique d’URL</h3>\n" ++
      "<pre><code data-language=\"bend\">&lt;a href={page_url}\n" ++
      "   hx-boost=\"true\"\n" ++
      "   hx-target=\"#article-feed\"\n" ++
      "   hx-swap=\"outerHTML\"\n" ++
      "   hx-push-url=\"true\"&gt;Suivant&lt;/a&gt;</code></pre>\n" ++
      "<h3>Recherche en direct avec debounce</h3>\n" ++
      "<pre><code data-language=\"bend\">&lt;form method=\"get\" action={url(\"/browse\")}\n" ++
      "      hx-get={url(\"/browse\")}\n" ++
      "      hx-trigger=\"input delay:300ms, submit\"\n" ++
      "      hx-target=\"#results\"\n" ++
      "      hx-swap=\"outerHTML\"\n" ++
      "      hx-push-url=\"true\"&gt;\n" ++
      "  &lt;input name=\"q\" type=\"search\" /&gt;\n" ++
      "&lt;/form&gt;</code></pre>\n" ++
      "<h3>Charger un formulaire séparément</h3>\n" ++
      "<p>Quand un formulaire dépend uniquement d’un paramètre du chemin et d’un utilisateur connecté, donnez-lui son propre GET. La page de l’article peut charger ce formulaire avec htmx. Cela ajoute une requête à l’ouverture de la page. Chaque vérification évite ensuite les lectures de l’article et de ses commentaires.</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;div id={\"comment-slot-\" ++ Gen.encode_ArticleSlug(slug)} hx-preserve=\"true\"&gt;\n  &lt;a\n    href={url(\"/article/{slug}/comments\")}\n    hx-get={url(\"/article/{slug}/comments\")}\n    hx-trigger=\"load\"\n    hx-select=\"#comment-form\"\n    hx-swap=\"outerHTML ignoreTitle:true\"\n    hx-push-url=\"false\"\n  &gt;Write a comment&lt;/a&gt;\n&lt;/div&gt;</code></pre>\n" ++
      "<p>Le lien fonctionne sans JavaScript. Avec htmx, <code>load</code> charge la page et <code>hx-select</code> en extrait le formulaire. Donnez au conteneur un identifiant stable par article. Avec <code>hx-preserve</code>, Auto Refresh conserve la saisie et le focus quand la liste change.</p>\n" ++
      "<h3>Mutation + Auto Refresh (204) et vidage de champ</h3>\n" ++
      "<p>Quand un POST htmx modifie PostgreSQL et qu’Auto Refresh redessine la zone, renvoyez <code>204 No Content</code> avec <code>hx-swap=\"none\"</code> et <code>hx-push-url=\"false\"</code>. Ajoutez <code>data-bwf-clear-on-204=\"body\"</code> au formulaire pour vider le champ <code>body</code> après un <code>204</code> uniquement si l’utilisateur n’a pas déjà modifié le texte :</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;form id=\"comment-form\" method=\"post\" action={url(\"/article/{slug}/comments\")}\n" ++
      "      hx-swap=\"none\" hx-push-url=\"false\"\n" ++
      "      data-bwf-clear-on-204=\"body\"&gt;\n" ++
      "  &lt;textarea name=\"body\" required&gt;&lt;/textarea&gt;\n" ++
      "  &lt;button type=\"submit\"&gt;Publier&lt;/button&gt;\n" ++
      "&lt;/form&gt;</code></pre>\n" ++
      "<h3>Boutons HTTP DELETE typés (<code>hx-delete</code>)</h3>\n" ++
      "<p>Utilisez <code>hx-delete={url(\"...\")}</code> sur un simple bouton pour appeler une vraie route <code>DELETE</code> déclarée dans <code>openapi.yaml</code> (par exemple <code>routes/article/_slug/favorite/delete.bend</code>). BWF vérifie le chemin et les captures à la compilation et envoie automatiquement le jeton CSRF de la session :</p>\n" ++
      "<pre><code data-language=\"bend\">&lt;button type=\"button\"\n" ++
      "        hx-delete={url(\"/article/{slug}/favorite\")}\n" ++
      "        hx-swap=\"none\" hx-push-url=\"false\"&gt;Retirer des favoris&lt;/button&gt;</code></pre>"}},
    Book.Section{"validation", "Vérifier un groupe de champs", Html.Trusted{
      "<pre><code data-language=\"html\">&lt;button type=\"button\" hx-post={url(\"/register\")}\n" ++
      "        hx-headers='{\"BWF-Validate\":\"username,email\"}'\n" ++
      "        hx-select=\"#username-feedback, #email-feedback\"\n" ++
      "        hx-target=\"#identity-feedback\" hx-sync=\"this:replace\"&gt;\n" ++
      "  Vérifier le nom et l’adresse\n" ++
      "&lt;/button&gt;\n" ++
      "&lt;div id=\"identity-feedback\" aria-live=\"polite\"&gt;\n" ++
      "  &lt;div id=\"username-feedback\"&gt;{username_message}&lt;/div&gt;\n" ++
      "  &lt;div id=\"email-feedback\"&gt;{email_message}&lt;/div&gt;\n" ++
      "&lt;/div&gt;</code></pre>\n" ++
      "<p>Placez ce bouton dans le <a href=\"/fr/chapitres/formulaires#introduction\">formulaire d’inscription</a> et activez la <a href=\"/fr/chapitres/validation#contract\">validation en cours de saisie</a>.</p>\n" ++
      "<p>BSX vérifie la destination du POST et ajoute <code>hx-params=\"username,email\"</code>. Le mot de passe reste dans le navigateur. BWF transmet le jeton CSRF dans <code>X-CSRF-Token</code>.</p>\n" ++
      "<p>Dans cette variante, regroupez les deux messages sous une seule cible. Chaque identifiant apparaît une fois. <code>hx-select</code> extrait les deux messages du formulaire renvoyé. BWF ignore la réponse si une valeur a changé. Gardez l’en-tête sur le bouton pour permettre la soumission finale.</p>"}},
    Book.Section{"redirects", "Redirections sous htmx", Html.Trusted{
      "<p>Lorsqu’une redirection <code>303</code> (ex. redirection vers <code>/login</code> sur une route protégée) répond à une requête de fragment, BWF la transforme automatiquement en <code>200</code> avec l’en-tête <code>HX-Location: &lt;url&gt;</code> afin que HTMX affiche la destination dans le corps de la page.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Comparer les deux représentations avec curl</h3>\n" ++
      "<pre><code data-language=\"shell\">curl -i 'http://127.0.0.1:18088/?page=1'\n" ++
      "curl -i -H 'HX-Request: true' -H 'HX-Target: article-feed' 'http://127.0.0.1:18088/?page=1'</code></pre>\n" ++
      "<p>La première réponse contient <code>&lt;html&gt;</code> ; la seconde commence directement par <code>&lt;div id=\"article-feed\"&gt;</code>.</p>"}}
  ]}

def assets_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"assets", Unit{}}, "Static Assets & Tailwind CSS",
    "Serve CSS, JavaScript modules, images, and fonts from static/, reference them safely with Static.asset_path, and build Tailwind CSS.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF maps the <code>static/</code> directory directly to <code>/static/</code> before application routing. Static requests bypass controllers, sessions, and PostgreSQL completely — making asset delivery fast and keeping styling available even on error pages.</p>\n" ++
      "<p>Everything under <code>static/</code> is public. Any file requiring authentication or authorization must be served through a regular OpenAPI route.</p>"}},
    Book.Section{"mapping", "Directory Mapping & HTML Helpers", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">File on disk</th><th scope=\"col\">Browser URL</th></tr></thead><tbody>\n" ++
      "<tr><td><code>static/app.css</code></td><td><code>/static/app.css</code></td></tr>\n" ++
      "<tr><td><code>static/app.mjs</code></td><td><code>/static/app.mjs</code></td></tr>\n" ++
      "<tr><td><code>static/images/logo.svg</code></td><td><code>/static/images/logo.svg</code></td></tr>\n" ++
      "<tr><td><code>static/fonts/inter.woff2</code></td><td><code>/static/fonts/inter.woff2</code></td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Reference public files in HTML via <code>Static.asset_path</code>, which prefixes <code>/static/</code> and percent-encodes special characters while preserving directory slashes:</p>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/Static.bend as Static\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "\n" ++
      "&lt;link rel=\"stylesheet\" href={Static.asset_path(\"app.css\")} /&gt;\n" ++
      "{@Html.script_module(Static.asset_path(\"app.mjs\"))}\n" ++
      "&lt;img src={Static.asset_path(\"images/logo.svg\")} alt=\"Logo\" /&gt;</code></pre>\n" ++
      "<p>The static handler supports <code>GET</code> and <code>HEAD</code>, sets <code>Content-Type</code> from the file extension (falling back to <code>application/octet-stream</code>), and returns <code>404</code> for missing files.</p>"}},
    Book.Section{"tailwind", "Tailwind CSS Setup", Html.Trusted{
      "<p>Keep your editable Tailwind entry point in <code>tailwind/app.css</code> and point <code>@source</code> at <code>routes/</code>, <code>components/</code> and <code>main.bend</code>:</p>\n" ++
      "<pre><code data-language=\"css\">@import \"tailwindcss\";\n" ++
      "@source \"../routes\";\n" ++
      "@source \"../components\";\n" ++
      "@source \"../main.bend\";</code></pre>\n" ++
      "<p>Running <code>bwf dev</code> or <code>bwf build</code> compiles <code>tailwind/app.css</code> into <code>static/app.css</code> and copies framework browser modules. Never edit generated files in <code>static/app.css</code> directly, as the next build overwrites them.</p>"}},
    Book.Section{"caching", "Caching & Deployment", Html.Trusted{
      "<p>The built-in static server sends <code>Cache-Control: max-age=0</code> and does not automatically add content hashes to filenames. When deploying behind a CDN or reverse proxy with long-lived caching, use versioned filenames (e.g. <code>Static.asset_path(\"site.v2.css\")</code>) and always ship the matching <code>static/</code> directory alongside your compiled binary.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3><code>/static/app.css</code> returns 404 in production</h3>\n" ++
      "<p>BWF resolves <code>static/</code> relative to the server’s current working directory. Start your binary from the directory containing <code>static/</code>, and verify with <code>curl -I http://127.0.0.1:18088/static/app.css</code>.</p>"}}
  ]}

def assets_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"assets", Unit{}}, "Assets statiques et Tailwind CSS",
    "Servir CSS, modules JavaScript, images et polices depuis static/, les référencer avec Static.asset_path et compiler Tailwind CSS.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF associe directement le dossier <code>static/</code> au préfixe <code>/static/</code> avant le routeur applicatif. Les requêtes statiques ne passent ni par les contrôleurs, ni par les sessions, ni par PostgreSQL — les feuilles de style restent ainsi disponibles même sur les pages d’erreur.</p>\n" ++
      "<p>Tout fichier placé dans <code>static/</code> est public. Un fichier nécessitant une autorisation doit être servi par une route OpenAPI classique.</p>"}},
    Book.Section{"mapping", "Correspondance des chemins et helpers HTML", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Fichier sur disque</th><th scope=\"col\">URL navigateur</th></tr></thead><tbody>\n" ++
      "<tr><td><code>static/app.css</code></td><td><code>/static/app.css</code></td></tr>\n" ++
      "<tr><td><code>static/app.mjs</code></td><td><code>/static/app.mjs</code></td></tr>\n" ++
      "<tr><td><code>static/images/logo.svg</code></td><td><code>/static/images/logo.svg</code></td></tr>\n" ++
      "<tr><td><code>static/fonts/inter.woff2</code></td><td><code>/static/fonts/inter.woff2</code></td></tr>\n" ++
      "</tbody></table>\n" ++
      "<p>Référencez les fichiers publics dans HTML avec <code>Static.asset_path</code>, qui préfixe <code>/static/</code> et encode les caractères spéciaux tout en conservant les séparateurs de dossier :</p>\n" ++
      "<pre><code data-language=\"bend\">import bend-web-framework@0.1.2.0/Static.bend as Static\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "\n" ++
      "&lt;link rel=\"stylesheet\" href={Static.asset_path(\"app.css\")} /&gt;\n" ++
      "{@Html.script_module(Static.asset_path(\"app.mjs\"))}\n" ++
      "&lt;img src={Static.asset_path(\"images/logo.svg\")} alt=\"Logo\" /&gt;</code></pre>\n" ++
      "<p>Le serveur statique répond aux méthodes <code>GET</code> et <code>HEAD</code>, déduit <code>Content-Type</code> de l’extension (sinon <code>application/octet-stream</code>) et renvoie <code>404</code> si le fichier manque.</p>"}},
    Book.Section{"tailwind", "Configuration Tailwind CSS", Html.Trusted{
      "<p>Placez votre point d’entrée Tailwind éditable dans <code>tailwind/app.css</code> en pointant <code>@source</code> vers <code>routes/</code>, <code>components/</code> et <code>main.bend</code> :</p>\n" ++
      "<pre><code data-language=\"css\">@import \"tailwindcss\";\n" ++
      "@source \"../routes\";\n" ++
      "@source \"../components\";\n" ++
      "@source \"../main.bend\";</code></pre>\n" ++
      "<p><code>bwf dev</code> et <code>bwf build</code> compilent <code>tailwind/app.css</code> vers <code>static/app.css</code> et préparent les modules navigateur du framework. Ne modifiez pas directement <code>static/app.css</code>, car la prochaine compilation l’écrasera.</p>"}},
    Book.Section{"caching", "Cache et déploiement", Html.Trusted{
      "<p>Le serveur intégré envoie <code>Cache-Control: max-age=0</code> et n’ajoute pas d’empreinte automatique aux noms de fichiers. Derrière un CDN ou un reverse proxy à cache long, versionnez vos noms de fichiers (ex. <code>Static.asset_path(\"site.v2.css\")</code>) et déployez toujours le dossier <code>static/</code> correspondant avec le binaire.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3><code>/static/app.css</code> renvoie 404 en production</h3>\n" ++
      "<p>BWF cherche <code>static/</code> relativement au répertoire courant du serveur. Lancez le binaire depuis le dossier contenant <code>static/</code> et vérifiez avec <code>curl -I http://127.0.0.1:18088/static/app.css</code>.</p>"}}
  ]}
