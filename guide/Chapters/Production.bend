import Base
import bend-web-framework@0.1.1.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def deployment_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"deploiement", Unit{}}, "Deployment",
    "Build a native release binary with its matching static assets, migrate PostgreSQL, configure HTTPS and WebSockets, and verify every boundary.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>A BWF production deployment consists of three independent artifacts that must match the same release: the compiled native executable (<code>build/app</code>), the matching <code>static/</code> directory, and a PostgreSQL database migrated up to that release’s schema.</p>\n" ++
      "<p>Runtime configuration (<code>DATABASE_URL</code>, <code>BWF_PUBLIC_ORIGIN</code>) is supplied through environment variables so the exact same tested binary can be promoted across staging and production.</p>"}},
    Book.Section{"build", "Building the Release Binary", Html.Trusted{
      "<p>From the repository root with build dependencies installed:</p>\n" ++
      "<pre><code data-language=\"shell\">npm ci\n" ++
      "scripts/bwf build --target native\n" ++
      "test -x build/app\n" ++
      "test -f static/app.css</code></pre>\n" ++
      "<p>Package <code>build/app</code> together with <code>static/</code> and your <code>Migrations/</code> directory. Always start <code>./build/app</code> from the directory containing <code>static/</code> so <code>/static/...</code> resolves cleanly.</p>"}},
    Book.Section{"env", "Environment, HTTPS & Reverse Proxy", Html.Trusted{
      "<p>1. Apply migrations before starting the new binary:</p>\n" ++
      "<pre><code data-language=\"shell\">export DATABASE_URL=\"postgres://user:pass@db.internal:5432/myapp\"\n" ++
      "scripts/bwf migrate</code></pre>\n" ++
      "<p>2. Configure production HTTPS settings:</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Setting</th><th scope=\"col\">Production requirement</th></tr></thead><tbody>\n" ++
      "<tr><td><code>DATABASE_URL</code></td><td>PostgreSQL connection string for the migrated runtime database</td></tr>\n" ++
      "<tr><td><code>secure_cookies</code> (in <code>Controller.Config</code>)</td><td>Set to <code>True{}</code> behind HTTPS so session cookies carry the <code>Secure</code> flag</td></tr>\n" ++
      "<tr><td><code>BWF_PUBLIC_ORIGIN</code></td><td>Exact public HTTPS origin (e.g. <code>https://app.example.org</code>) required for Auto Refresh WebSockets</td></tr>\n" ++
      "<tr><td>Reverse proxy WebSockets</td><td>Forward <code>Upgrade</code> and <code>Connection</code> headers on <code>/_bwf/live</code> to the same backend instance</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<pre><code data-language=\"shell\">BWF_PUBLIC_ORIGIN=https://app.example.org ./build/app</code></pre>"}},
    Book.Section{"probes", "Verifying Every Boundary After Deploy", Html.Trusted{
      "<p>Process liveness, PostgreSQL connectivity, static assets, and WebSockets can fail independently. Probe each one after deployment:</p>\n" ++
      "<pre><code data-language=\"shell\"># 1. Process liveness (no DB required)\n" ++
      "curl -fsS https://app.example.org/healthz\n" ++
      "\n" ++
      "# 2. PostgreSQL + HTML/JSON controller\n" ++
      "curl -fsS https://app.example.org/\n" ++
      "\n" ++
      "# 3. Static asset directory\n" ++
      "curl -fsSI https://app.example.org/static/app.css</code></pre>\n" ++
      "<p>If Auto Refresh is enabled, open one page in two browser tabs and verify <code>/_bwf/live</code> returns <code>101 Switching Protocols</code> through your reverse proxy.</p>"}}
  ]}

def deployment_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"deploiement", Unit{}}, "Déploiement",
    "Compiler un binaire natif avec ses assets static/, migrer PostgreSQL, configurer HTTPS et WebSockets, puis vérifier chaque frontière.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Un déploiement BWF en production repose sur trois éléments indépendants qui doivent correspondre à la même version : le binaire natif compilé (<code>build/app</code>), le dossier <code>static/</code> produit lors du même build, et une base PostgreSQL migrée au schéma de cette version.</p>\n" ++
      "<p>La configuration d’exécution (<code>DATABASE_URL</code>, <code>BWF_PUBLIC_ORIGIN</code>) passe par l’environnement afin qu’un même binaire testé puisse être promu de staging en production.</p>"}},
    Book.Section{"build", "Compiler le binaire de production", Html.Trusted{
      "<p>Depuis la racine du dépôt avec les dépendances installées :</p>\n" ++
      "<pre><code data-language=\"shell\">npm ci\n" ++
      "scripts/bwf build --target native\n" ++
      "test -x build/app\n" ++
      "test -f static/app.css</code></pre>\n" ++
      "<p>Livrez <code>build/app</code> accompagné de <code>static/</code> et de <code>Migrations/</code>. Lancez toujours <code>./build/app</code> depuis le dossier contenant <code>static/</code> pour que <code>/static/...</code> soit servi correctement.</p>"}},
    Book.Section{"env", "Environnement, HTTPS et reverse proxy", Html.Trusted{
      "<p>1. Appliquez les migrations avant de démarrer le nouveau binaire :</p>\n" ++
      "<pre><code data-language=\"shell\">export DATABASE_URL=\"postgres://user:pass@db.internal:5432/myapp\"\n" ++
      "scripts/bwf migrate</code></pre>\n" ++
      "<p>2. Configurez les paramètres HTTPS de production :</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Paramètre</th><th scope=\"col\">Exigence en production</th></tr></thead><tbody>\n" ++
      "<tr><td><code>DATABASE_URL</code></td><td>Chaîne de connexion PostgreSQL vers la base migrée</td></tr>\n" ++
      "<tr><td><code>secure_cookies</code> (dans <code>Controller.Config</code>)</td><td>Passer à <code>True{}</code> derrière HTTPS pour activer l’attribut <code>Secure</code></td></tr>\n" ++
      "<tr><td><code>BWF_PUBLIC_ORIGIN</code></td><td>Origine HTTPS publique exacte (ex. <code>https://app.example.org</code>) requise pour Auto Refresh</td></tr>\n" ++
      "<tr><td>WebSockets reverse proxy</td><td>Transmettre <code>Upgrade</code> et <code>Connection</code> sur <code>/_bwf/live</code> vers la même instance</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<pre><code data-language=\"shell\">BWF_PUBLIC_ORIGIN=https://app.example.org ./build/app</code></pre>"}},
    Book.Section{"probes", "Vérifier chaque frontière après déploiement", Html.Trusted{
      "<p>Le processus, la base PostgreSQL, les fichiers statiques et les WebSockets peuvent échouer indépendamment. Vérifiez chacun d’eux :</p>\n" ++
      "<pre><code data-language=\"shell\"># 1. Santé du processus (sans base)\n" ++
      "curl -fsS https://app.example.org/healthz\n" ++
      "\n" ++
      "# 2. PostgreSQL + contrôleur HTML/JSON\n" ++
      "curl -fsS https://app.example.org/\n" ++
      "\n" ++
      "# 3. Dossier des fichiers statiques\n" ++
      "curl -fsSI https://app.example.org/static/app.css</code></pre>\n" ++
      "<p>Si Auto Refresh est activé, ouvrez une page dans deux onglets et vérifiez que <code>/_bwf/live</code> renvoie <code>101 Switching Protocols</code> à travers votre reverse proxy.</p>"}}
  ]}

def troubleshooting_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"depannage", Unit{}}, "Troubleshooting",
    "Quick index of common build, PostgreSQL, HTTP status, and Auto Refresh errors and how to diagnose each one.", [
    Book.Section{"build-pg", "Build & PostgreSQL Errors", Html.Trusted{
      "<h3><code>initdb</code> or <code>pg_ctl</code> not found during <code>bwf check</code></h3>\n" ++
      "<p>Typed SQL starts a disposable PostgreSQL instance at compile time and needs server binaries (not just <code>psql</code>):</p>\n" ++
      "<pre><code data-language=\"shell\">export BWF_PG_BIN=\"$(pg_config --bindir)\"\n" ++
      "scripts/bwf check</code></pre>\n" ++
      "<h3>Local cluster fails to start (<code>.bwf/postgres</code>)</h3>\n" ++
      "<p>Compare <code>.bwf/postgres/PG_VERSION</code> with <code>pg_config --version</code>. Point <code>BWF_PG_BIN</code> to the matching PostgreSQL installation or delete <code>.bwf/postgres</code> to reinitialize a fresh dev database.</p>\n" ++
      "<h3>Typed SQL reports unknown column or missing field</h3>\n" ++
      "<p>Confirm the migration adding the column is in <code>Migrations/</code> with a <code>.sql</code> suffix, and give computed expressions an explicit <code>AS field_name</code> matching your Bend record.</p>"}},
    Book.Section{"http", "HTTP Status Diagnostics", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Status</th><th scope=\"col\">Likely cause</th><th scope=\"col\">Where to look</th></tr></thead><tbody>\n" ++
      "<tr><td><code>400</code></td><td>Invalid path capture, bad query parameter, or repeated scalar query key</td><td>OpenAPI parameter schema &amp; request query string</td></tr>\n" ++
      "<tr><td><code>403</code></td><td>Missing or invalid <code>_csrf</code> field / <code>X-CSRF-Token</code> header</td><td>Confirm the GET route rendering the form uses <code>x-bwf-access: session</code> or <code>signed-in</code></td></tr>\n" ++
      "<tr><td><code>404</code></td><td>Unmatched path, missing DB record, or unauthorized resource hiding behind 404</td><td><code>openapi.yaml</code> path or <code>require_*</code> / SQL <code>WHERE</code> clause</td></tr>\n" ++
      "<tr><td><code>405</code></td><td>Path matched, wrong HTTP method</td><td>Inspect <code>Allow</code> response header and <code>&lt;form method&gt;</code></td></tr>\n" ++
      "<tr><td><code>406</code></td><td><code>Accept</code> header does not match any declared response content type</td><td><code>responses.*.content</code> in <code>openapi.yaml</code></td></tr>\n" ++
      "<tr><td><code>422</code></td><td>Form failed OpenAPI schema decoding or Bend domain validation</td><td>HTML input <code>name</code> attributes &amp; controller validator</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"live", "Auto Refresh & WebSocket Issues", Html.Trusted{
      "<h3>Page renders, but live updates do not appear</h3>\n" ++
      "<ol>\n" ++
      "<li>Check DevTools → Network → WS for <code>/_bwf/live</code> with status <code>101</code>.</li>\n" ++
      "<li>Confirm the server runs <code>Server.serve_with_refresh</code> and the layout renders <code>{@AutoRefresh.assets()}</code>.</li>\n" ++
      "<li>Verify PostgreSQL triggers exist on the watched tables:</li>\n" ++
      "</ol>\n" ++
      "<pre><code data-language=\"sql\">SELECT tgrelid::regclass FROM pg_trigger WHERE tgname = 'bwf_table_changed';</code></pre>\n" ++
      "<h3>WebSocket rejected behind HTTPS reverse proxy</h3>\n" ++
      "<p>Set <code>BWF_PUBLIC_ORIGIN</code> to the exact public HTTPS origin (scheme + host + port if non-standard), forward <code>Upgrade</code>/<code>Connection</code> headers on <code>/_bwf/live</code>, and ensure sticky routing so the GET and WebSocket hit the same instance.</p>"}}
  ]}

def troubleshooting_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"depannage", Unit{}}, "Dépannage",
    "Index rapide des erreurs courantes de compilation, PostgreSQL, statuts HTTP et Auto Refresh, et comment les diagnostiquer.", [
    Book.Section{"build-pg", "Erreurs de build et PostgreSQL", Html.Trusted{
      "<h3><code>initdb</code> ou <code>pg_ctl</code> introuvable pendant <code>bwf check</code></h3>\n" ++
      "<p>Typed SQL lance une instance PostgreSQL temporaire à la compilation et a besoin des exécutables serveur (pas seulement <code>psql</code>) :</p>\n" ++
      "<pre><code data-language=\"shell\">export BWF_PG_BIN=\"$(pg_config --bindir)\"\n" ++
      "scripts/bwf check</code></pre>\n" ++
      "<h3>Le cluster local <code>.bwf/postgres</code> refuse de démarrer</h3>\n" ++
      "<p>Comparez <code>.bwf/postgres/PG_VERSION</code> à <code>pg_config --version</code>. Sélectionnez la version correspondante avec <code>BWF_PG_BIN</code> ou supprimez <code>.bwf/postgres</code> pour repartir d’une base locale neuve.</p>\n" ++
      "<h3>Typed SQL signale une colonne inconnue ou un champ manquant</h3>\n" ++
      "<p>Vérifiez que la migration est bien dans <code>Migrations/</code> avec l’extension <code>.sql</code>, et ajoutez un alias explicite <code>AS nom_du_champ</code> sur chaque expression calculée.</p>"}},
    Book.Section{"http", "Diagnostic par statut HTTP", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Statut</th><th scope=\"col\">Cause probable</th><th scope=\"col\">Où vérifier</th></tr></thead><tbody>\n" ++
      "<tr><td><code>400</code></td><td>Capture invalide, query invalide ou clé scalaire répétée</td><td>Schéma du paramètre dans <code>openapi.yaml</code> et query string</td></tr>\n" ++
      "<tr><td><code>403</code></td><td>Champ <code>_csrf</code> ou en-tête <code>X-CSRF-Token</code> manquant ou invalide</td><td>Vérifiez que le GET affichant le formulaire utilise <code>x-bwf-access: session</code> ou <code>signed-in</code></td></tr>\n" ++
      "<tr><td><code>404</code></td><td>Route absente, ligne SQL introuvable ou ressource non autorisée masquée en 404</td><td>Chemin dans <code>openapi.yaml</code> ou <code>require_*</code> / clause SQL <code>WHERE</code></td></tr>\n" ++
      "<tr><td><code>405</code></td><td>Chemin trouvé mais mauvaise méthode HTTP</td><td>En-tête de réponse <code>Allow</code> et attribut <code>method</code> du formulaire</td></tr>\n" ++
      "<tr><td><code>406</code></td><td>En-tête <code>Accept</code> incompatible avec les formats déclarés</td><td><code>responses.*.content</code> dans <code>openapi.yaml</code></td></tr>\n" ++
      "<tr><td><code>422</code></td><td>Échec de décodage du schéma OpenAPI ou règle métier Bend</td><td>Attributs <code>name</code> des champs HTML et validateur du contrôleur</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"live", "Problèmes Auto Refresh et WebSocket", Html.Trusted{
      "<h3>La page s’affiche mais les mises à jour en direct n’arrivent pas</h3>\n" ++
      "<ol>\n" ++
      "<li>Vérifiez dans DevTools → Réseau → WS que <code>/_bwf/live</code> répond <code>101</code>.</li>\n" ++
      "<li>Vérifiez que le serveur utilise <code>Server.serve_with_refresh</code> et que le layout inclut <code>{@AutoRefresh.assets()}</code>.</li>\n" ++
      "<li>Vérifiez que les triggers PostgreSQL sont installés sur les tables surveillées :</li>\n" ++
      "</ol>\n" ++
      "<pre><code data-language=\"sql\">SELECT tgrelid::regclass FROM pg_trigger WHERE tgname = 'bwf_table_changed';</code></pre>\n" ++
      "<h3>WebSocket refusée derrière un reverse proxy HTTPS</h3>\n" ++
      "<p>Configurez <code>BWF_PUBLIC_ORIGIN</code> avec l’origine HTTPS publique exacte, transmettez les en-têtes <code>Upgrade</code>/<code>Connection</code> sur <code>/_bwf/live</code> et assurez-vous que le GET et la WebSocket arrivent sur la même instance.</p>"}}
  ]}
