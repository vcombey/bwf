import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def installation_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"installation", Unit{}}, "Installing BWF",
    "Install the bwf command and start a project without PostgreSQL.", [
    Book.Section{"prerequisites", "Prerequisites", Html.Trusted{
      "<p>The macOS and Linux bundle includes Bend, Bun, libyaml and the tools needed to serve the first page. Install Clang for native builds. Install the PostgreSQL server tools when the project has SQL migrations.</p>"}},
    Book.Section{"install-cli", "Install BWF", Html.Trusted{
      "<p>On macOS or Linux (ARM64 or x86_64), install the launcher with Homebrew. The first invocation downloads the runtime. You can also use the <a href=\"https://github.com/vcombey/bwf/blob/main/docs/cli.md#install-a-release\">standalone installer</a>.</p><pre><code data-language=\"shell\">brew install vcombey/tap/bwf\nbwf --version</code></pre>"}},
    Book.Section{"setup", "Install a local build", Html.Trusted{
      "<p>To build the CLI from the framework checkout, install Python 3, Node.js 22.12 or newer with npm, Bun 1.4.1, Clang and the libyaml development files. Add <code>~/.local/bin</code> to <code>PATH</code> if needed.</p><pre><code data-language=\"shell\">./scripts/setup\nbwf --version</code></pre>"}},
    Book.Section{"first-server", "Run a starter app", Html.Trusted{
      "<pre><code data-language=\"shell\">bwf new hello\ncd hello\nbwf doctor\nbwf dev</code></pre>\n<p>Open the displayed URL. BWF tries ports starting at 18088 and keeps the same URL across saves. To require a specific port, use <code>bwf dev --port 8080</code>. Replace the contents of <code>routes/get.bend</code> with this action.</p>" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import ../Gen/Types.bend as Gen\n\n" ++
      "def action(context: Controller.Config) -&gt; IO(Gen.HomeResponse):\n" ++
      "  do IO&lt;Gen.HomeResponse&gt;:\n" ++
      "    return Gen.Home200{&lt;h1&gt;Hello, Bend!&lt;/h1&gt;}</code></pre>\n" ++
      "<p>Save and reload to see the new heading. The <code>GET /</code> operation in <code>openapi.yaml</code> points BWF to <code>routes/get.bend</code>. <code>Gen.Home200</code> returns the page content, and <code>routes/layout.bend</code> supplies the shared layout.</p>"}},
    Book.Section{"startup", "Server startup", Html.Trusted{
      "<p>The starter imports <code>./Env.bend</code> and <code>./Gen/Routes.bend</code> in <code>main.bend</code>. The <code>app</code> function dispatches requests. The entry point reads the port and starts the server.</p>" ++
      "<pre><code data-language=\"bend\">def app(config: Controller.Config, request: Http.Request) -&gt; IO(Http.Response):\n  GenRoutes.dispatch(config, request)\n\ndef main() -&gt; IO(Unit):\n  do IO&lt;Unit&gt;:\n    port : U32 &lt;- Env.port(\"BWF_PORT\", 18088)\n    config : Controller.Config = Controller.Config{\"\", \"/\", False{}}\n    Server.serve_with(~Controller.Config, ~app, config, \"127.0.0.1\", port)</code></pre>" ++
      "<p>During development, BWF reserves a port and passes it in <code>BWF_PORT</code>. For the standalone binary, <code>Env.port</code> defaults to 18088 if the variable is absent and rejects values outside 1–65535.</p>"}},
    Book.Section{"migrate-project", "Migrate an existing project", Html.Trusted{
      "<p>If your project still uses <code>import Bwf.Controller as Controller</code>, back up your files and review the proposed changes before applying them.</p>" ++
      "<pre><code data-language=\"shell\">bwf migrate-project\nbwf migrate-project --apply\nbwf check\nbwf dev</code></pre>" ++
      "<p>The migration updates recognized imports and records the version in <code>.bwf-project</code>. It preserves your aliases and startup code. Use <code>{@Htmx.assets()}</code> in the layout to insert the HTML assets. BWF regenerates <code>Gen/</code> during checking. The separate <code>bwf migrate</code> command applies SQL migrations.</p>"}},
    Book.Section{"dev-server", "Start the Journal reference app", Html.Trusted{
      "<p>From the BWF repository root, start the Journal reference app under <code>examples/canonical/</code>.</p>\n" ++
      "<pre><code data-language=\"shell\">cd examples/canonical\nnpm ci\nbwf dev</code></pre>\n" ++
      "<p>On first run, <code>bwf dev</code> initializes a local PostgreSQL cluster in <code>.bwf/postgres</code>, applies migrations, builds assets, compiles the app, and prints the local URL.</p>\n" ++
      "<p>Next: build the app yourself step by step in <a href=\"/chapitres/journal\">Your First Project</a>, or read <a href=\"/chapitres/architecture\">Architecture</a> for an overview of how all layers fit together.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3><code>initdb</code> or <code>pg_ctl</code> not found</h3>\n" ++
      "<p>Having the <code>psql</code> client is not enough: BWF needs the PostgreSQL server binaries. Point <code>BWF_PG_BIN</code> to their directory:</p>\n" ++
      "<pre><code data-language=\"shell\">export BWF_PG_BIN=\"$(pg_config --bindir)\"\n" ++
      "bwf check</code></pre>\n" ++
      "<h3>PostgreSQL major version mismatch on <code>.bwf/postgres</code></h3>\n" ++
      "<p>Check <code>.bwf/postgres/PG_VERSION</code> against <code>pg_config --version</code>. Either select the matching PostgreSQL binary via <code>BWF_PG_BIN</code> or remove <code>.bwf/postgres</code> to reinitialize a fresh local cluster.</p>"}}
  ]}

def installation_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"installation", Unit{}}, "Installer BWF",
    "Installez la commande bwf et démarrez un projet sans PostgreSQL.", [
    Book.Section{"prerequisites", "Prérequis", Html.Trusted{
      "<p>La distribution pour macOS et Linux fournit Bend, Bun, libyaml et les outils de compilation de la première page. Installez Clang pour la cible native. Ajoutez les outils serveur PostgreSQL si le projet contient des migrations SQL.</p>"}},
    Book.Section{"install-cli", "Installer BWF", Html.Trusted{
      "<p>Sur macOS ou Linux (ARM64 ou x86_64), installez la commande avec Homebrew. Le premier lancement télécharge les outils nécessaires. Vous pouvez aussi utiliser le <a href=\"https://github.com/vcombey/bwf/blob/main/docs/cli.md#install-a-release\">script d’installation autonome</a>.</p><pre><code data-language=\"shell\">brew install vcombey/tap/bwf\nbwf --version</code></pre>"}},
    Book.Section{"setup", "Installer une version locale", Html.Trusted{
      "<p>Pour construire la commande depuis le dépôt du framework, installez Python 3, Node.js 22.12 ou ultérieur avec npm, Bun 1.4.1, Clang et les fichiers de développement de libyaml. Ajoutez <code>~/.local/bin</code> au <code>PATH</code> si nécessaire.</p><pre><code data-language=\"shell\">./scripts/setup\nbwf --version</code></pre>"}},
    Book.Section{"first-server", "Démarrer un projet", Html.Trusted{
      "<pre><code data-language=\"shell\">bwf new bonjour\ncd bonjour\nbwf doctor\nbwf dev</code></pre>\n<p>Ouvrez l’URL affichée. BWF essaie les ports à partir de 18088 et conserve la même URL à chaque sauvegarde. Pour imposer un port, utilisez <code>bwf dev --port 8080</code>. Remplacez le contenu de <code>routes/get.bend</code> par cette action.</p>" ++
      "<pre><code data-language=\"bend\">import Base\n" ++
      "import bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++
      "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
      "import ../Gen/Types.bend as Gen\n\n" ++
      "def action(context: Controller.Config) -&gt; IO(Gen.HomeResponse):\n" ++
      "  do IO&lt;Gen.HomeResponse&gt;:\n" ++
      "    return Gen.Home200{&lt;h1&gt;Bonjour Bend !&lt;/h1&gt;}</code></pre>\n" ++
      "<p>Enregistrez et rechargez la page pour voir le nouveau titre. L’opération <code>GET /</code> dans <code>openapi.yaml</code> indique à BWF d’utiliser <code>routes/get.bend</code>. <code>Gen.Home200</code> renvoie le contenu de la page, et <code>routes/layout.bend</code> fournit le layout commun.</p>"}},
    Book.Section{"startup", "Démarrage du serveur", Html.Trusted{
      "<p>Le projet généré importe <code>./Env.bend</code> et <code>./Gen/Routes.bend</code> dans <code>main.bend</code>. La fonction <code>app</code> transmet chaque requête au routeur. Le point d’entrée lit le port et lance le serveur.</p>" ++
      "<pre><code data-language=\"bend\">def app(config: Controller.Config, request: Http.Request) -&gt; IO(Http.Response):\n  GenRoutes.dispatch(config, request)\n\ndef main() -&gt; IO(Unit):\n  do IO&lt;Unit&gt;:\n    port : U32 &lt;- Env.port(\"BWF_PORT\", 18088)\n    config : Controller.Config = Controller.Config{\"\", \"/\", False{}}\n    Server.serve_with(~Controller.Config, ~app, config, \"127.0.0.1\", port)</code></pre>" ++
      "<p>En développement, BWF réserve le port et le transmet dans <code>BWF_PORT</code>. Pour le binaire autonome, <code>Env.port</code> utilise 18088 si la variable est absente et refuse les valeurs hors de la plage 1 à 65535.</p>"}},
    Book.Section{"migrate-project", "Migrer un projet existant", Html.Trusted{
      "<p>Si votre projet utilise encore <code>import Bwf.Controller as Controller</code>, sauvegardez vos fichiers et examinez les changements proposés avant de les appliquer.</p>" ++
      "<pre><code data-language=\"shell\">bwf migrate-project\nbwf migrate-project --apply\nbwf check\nbwf dev</code></pre>" ++
      "<p>La migration met à jour les imports reconnus et inscrit la version dans <code>.bwf-project</code>. Elle conserve vos alias et votre code de démarrage. Dans le layout, utilisez <code>{@Htmx.assets()}</code> pour insérer les ressources HTML. BWF régénère <code>Gen/</code> lors de la vérification. La commande <code>bwf migrate</code> concerne les migrations SQL.</p>"}},
    Book.Section{"dev-server", "Démarrer l’application de référence Journal", Html.Trusted{
      "<p>Depuis la racine du dépôt BWF, démarrez l’application de référence Journal qui se trouve dans <code>examples/canonical/</code>.</p>\n" ++
      "<pre><code data-language=\"shell\">cd examples/canonical\nnpm ci\nbwf dev</code></pre>\n" ++
      "<p>Au premier lancement, <code>bwf dev</code> crée un cluster PostgreSQL local dans <code>.bwf/postgres</code>, applique les migrations, compile les assets et le serveur, puis affiche l’URL locale.</p>\n" ++
      "<p>Suite : construisez l’application étape par étape dans <a href=\"/fr/chapitres/journal\">Votre premier projet</a>, ou lisez <a href=\"/fr/chapitres/architecture\">Architecture</a> pour la vue d’ensemble.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3><code>initdb</code> ou <code>pg_ctl</code> introuvable</h3>\n" ++
      "<p>Le client <code>psql</code> seul ne suffit pas : BWF a besoin des exécutables serveur PostgreSQL. Indiquez leur dossier avec <code>BWF_PG_BIN</code> :</p>\n" ++
      "<pre><code data-language=\"shell\">export BWF_PG_BIN=\"$(pg_config --bindir)\"\n" ++
      "bwf check</code></pre>\n" ++
      "<h3>Incompatibilité de version majeure sur <code>.bwf/postgres</code></h3>\n" ++
      "<p>Comparez <code>.bwf/postgres/PG_VERSION</code> à <code>pg_config --version</code>. Sélectionnez la version correspondante via <code>BWF_PG_BIN</code> ou supprimez <code>.bwf/postgres</code> pour repartir sur une base locale neuve.</p>"}}
  ]}

def architecture_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"architecture", Unit{}}, "Architecture",
    "Understand how a BWF project is structured, how requests flow through the stack, and the design principles behind the framework.", [
    Book.Section{"philosophy", "Design Philosophy", Html.Trusted{
      "<p>BWF is built around one rule: <strong>whenever two parts of a web application must agree on a shape, they share one source of truth checked at compile time</strong>.</p>\n" ++
      "<ul>\n" ++
      "<li><strong>OpenAPI is the HTTP contract.</strong> Routes, path/query parameters, form bodies, access levels, and response variants are declared once in <code>openapi.yaml</code>. BWF maps each path and verb to <code>routes/&lt;segments&gt;/&lt;verb&gt;.bend</code> and generates the router, decoders, typed URL builders, and action signatures internally.</li>\n" ++
      "<li><strong>PostgreSQL is the data contract.</strong> Schema lives in plain SQL migrations. At build time, PostgreSQL itself describes every Typed SQL query so parameter types, column nullability, cardinality, and record projections are checked by Bend.</li>\n" ++
      "<li><strong>The server owns HTML representations.</strong> Inline HTML compiles directly inside ordinary <code>.bend</code> route files alongside Typed SQL — no separate template language needed. Ordinary links and forms work without JavaScript; htmx requests partial fragments or sends typed <code>DELETE</code>/<code>POST</code> mutations; Auto Refresh replays subscribed GET actions when PostgreSQL commits a relevant change.</li>\n" ++
      "<li><strong>Compile-time types do not replace runtime boundaries.</strong> External HTTP input is still decoded at runtime, SQL can still fail on constraints or outages (<code>Sql.Outcome</code>), and resource ownership rules live explicitly in your actions and SQL predicates.</li>\n" ++
      "</ul>"}},
    Book.Section{"lifecycle", "Request Lifecycle", Html.Trusted{
      "<p>Every incoming HTTP request moves through six explicit stages:</p>\n" ++
      "<ol>\n" ++
      "<li><strong>Static files (<code>/static/</code>)</strong> — Served directly from disk before routing, with no session or database lookup.</li>\n" ++
      "<li><strong>Route &amp; method matching</strong> — Generated internally from <code>openapi.yaml</code> and mounted via <code>GenRoutes.dispatch</code> in <code>main.bend</code>. Unknown path returns <code>404</code>; wrong method returns <code>405</code> with <code>Allow</code>.</li>\n" ++
      "<li><strong>Boundary decoding &amp; access check</strong> — Path captures, query parameters, form/JSON bodies, session cookies (<code>x-bwf-access</code>), and CSRF tokens are validated before your action runs. An invalid submission can return <code>400</code>, <code>403</code> or <code>422</code>. Anonymous access to a <code>signed-in</code> route redirects to login.</li>\n" ++
      "<li><strong>Route handler</strong> — A route normally exposes <code>action</code>. For <a href=\"/chapitres/validation\">live validation</a>, BWF calls <code>validate</code> when present. Preview requests return HTML or JSON with status 200, even for an invalid field.</li>\n" ++
      "<li><strong>HTML and CSRF</strong> — After the action, BWF wraps the page in the layouts along its route and merges their <code>&lt;head&gt;</code> tags. Fragments skip the layouts. BWF adds CSRF tokens to local POST forms and htmx mutations.</li>\n" ++
      "<li><strong>Live sync (optional)</strong> — Pages wrapped in <code>Live.autoRefreshWith</code> register their subscription; future PostgreSQL commits replay the GET and patch the DOM over <code>/_bwf/live</code>.</li>\n" ++
      "</ol>"}},
    Book.Section{"layout", "Directory Structure", Html.Trusted{
      "<p>A standard BWF application (such as <code>examples/canonical/</code>) keeps routing, SQL, and HTML together under <code>routes/</code> with a single explicit entry point in <code>main.bend</code>:</p>\n" ++
      "<pre><code data-language=\"shell\">my-app/\n" ++
      "├── main.bend             # Server startup and GenRoutes.dispatch\n" ++
      "├── openapi.yaml          # HTTP contract: routes, schemas, access levels, responses, MCP flags\n" ++
      "├── Config.bend           # Shared UI hooks (e.g. default field error renderer)\n" ++
      "├── messages.mf2.json     # Optional MessageFormat 2 translation catalog\n" ++
      "├── Migrations/           # Ordered PostgreSQL migration files (001_*.sql, ...)\n" ++
      "├── Model/                # Pure Bend domain validation &amp; helpers\n" ++
      "├── components/           # Shared HTML components\n" ++
      "│   └── Feed.bend\n" ++
      "├── routes/               # One .bend file per HTTP verb (SQL + action + inline HTML)\n" ++
      "│   ├── layout.bend       # Shared HTML document\n" ++
      "│   ├── not_found.bend    # Default site 404\n" ++
      "│   ├── error.bend        # Default site 500\n" ++
      "│   ├── get.bend          # GET /\n" ++
      "│   ├── articles/\n" ++
      "│   │   └── post.bend     # POST /articles\n" ++
      "│   └── article/\n" ++
      "│       └── _slug/\n" ++
      "│           ├── get.bend  # GET /article/{slug}\n" ++
      "│           └── delete.bend # DELETE /article/{slug}\n" ++
      "├── tailwind/             # Editable Tailwind CSS entry point\n" ++
      "└── static/               # Public assets served under /static/</code></pre>"}},
    Book.Section{"boundaries", "What Is Checked When", Html.Trusted{
      "<p>BWF builds <code>Gen/Types.bend</code> from the OpenAPI contract and migrated database, <code>Gen/Routes.bend</code> from the contract and controllers, and <code>Gen/Messages.bend</code> from <code>messages.mf2.json</code>. Add <code>/Gen/</code> to <code>.gitignore</code>. After <code>bwf check</code>, inspect <code>Gen/Db.openapi.yaml</code> for the available database schemas.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Check</th><th scope=\"col\">When</th><th scope=\"col\">Mechanism</th></tr></thead><tbody>\n" ++
      "<tr><td>Missing or orphan route file in <code>routes/</code></td><td>Build time</td><td>Internal filesystem route binding (<code>import ./Gen/Routes.bend as GenRoutes</code>)</td></tr>\n" ++
      "<tr><td>Broken link / htmx URL or wrong parameter type</td><td>Build time</td><td><code>url(\"...\")</code> in HTML attributes &amp; plain Bend expressions</td></tr>\n" ++
      "<tr><td>Missing required or unknown HTML form field</td><td>Build time</td><td>Form control check on <code>&lt;form method=\"post\" action={url(...)}&gt;</code></td></tr>\n" ++
      "<tr><td>Invalid SQL column, type mismatch, missing alias</td><td>Build time</td><td>PostgreSQL <code>PREPARE</code> against migrated schema</td></tr>\n" ++
      "<tr><td>Wrong HTTP status or JSON/HTML response body type</td><td>Build time</td><td>Dependent <code>Gen.Handler(op)</code> signature for <code>action</code></td></tr>\n" ++
      "<tr><td>Missing translation key or wrong placeholder type</td><td>Build time</td><td><code>.mf2.json</code> compiler</td></tr>\n" ++
      "<tr><td>Malformed HTTP input, expired session, CSRF token</td><td>Runtime (router)</td><td>Generated decoders &amp; session middleware</td></tr>\n" ++
      "<tr><td>Resource ownership, DB outages, unique conflicts</td><td>Runtime (action)</td><td>SQL predicates &amp; <code>Sql.Outcome</code> handling</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"cli", "Essential CLI Commands", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Command</th><th scope=\"col\">Description</th></tr></thead><tbody>\n" ++
      "<tr><td><code>bwf dev</code></td><td>Start the development server with hot reload and prepare PostgreSQL when required</td></tr>\n" ++
      "<tr><td><code>bwf sync</code></td><td>Scaffold missing <code>routes/.../&lt;verb&gt;.bend</code> files from <code>openapi.yaml</code> with typed <code>action</code> bindings and warn on orphan verb files</td></tr>\n" ++
      "<tr><td><code>bwf check</code></td><td>Stage OpenAPI, routes, inline HTML, i18n, and Typed SQL, then typecheck without writing a binary</td></tr>\n" ++
      "<tr><td><code>bwf build</code></td><td>Compile production binary (default <code>build/app</code>) and prepare <code>static/</code> assets</td></tr>\n" ++
      "<tr><td><code>bwf migrate</code></td><td>Apply pending SQL migrations and install Auto Refresh triggers on <code>DATABASE_URL</code></td></tr>\n" ++
      "<tr><td><code>bwf test</code></td><td>Run the application test entry point in <code>tests/main.bend</code></td></tr>\n" ++
      "</tbody></table>"}}
  ]}

def architecture_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"architecture", Unit{}}, "Architecture",
    "Structure d’un projet BWF, cycle de vie d’une requête HTTP et principes de conception du framework.", [
    Book.Section{"philosophy", "Philosophie de conception", Html.Trusted{
      "<p>BWF repose sur une règle simple : <strong>dès que deux parties d’une application web doivent s’accorder sur une forme de données, elles partagent une source unique vérifiée à la compilation</strong>.</p>\n" ++
      "<ul>\n" ++
      "<li><strong>OpenAPI est le contrat HTTP.</strong> Routes, paramètres de chemin et de query, formulaires, niveaux d’accès et variantes de réponse sont déclarés une seule fois dans <code>openapi.yaml</code>. BWF associe chaque chemin et verbe à <code>routes/&lt;segments&gt;/&lt;verbe&gt;.bend</code> et génère en interne le routeur, les décodeurs, les constructeurs d’URL typés et les signatures d’actions.</li>\n" ++
      "<li><strong>PostgreSQL est le contrat de données.</strong> Le schéma est écrit en SQL dans des migrations. À la compilation, PostgreSQL décrit lui-même chaque requête Typed SQL pour que Bend vérifie les paramètres, la nullabilité, la cardinalité et les projections en records.</li>\n" ++
      "<li><strong>Le serveur reste maître du HTML.</strong> Le HTML en ligne se compile directement dans des fichiers <code>.bend</code> ordinaires aux côtés de Typed SQL — sans langage de gabarit séparé. Les liens et formulaires classiques fonctionnent sans JavaScript ; htmx demande des fragments ou envoie des mutations <code>DELETE</code>/<code>POST</code> typées ; Auto Refresh rejoue les GET abonnés quand PostgreSQL valide une écriture pertinente.</li>\n" ++
      "<li><strong>Les types ne remplacent pas les frontières d’exécution.</strong> Les entrées HTTP restent décodées à l’exécution, SQL peut échouer sur une contrainte ou une coupure (<code>Sql.Outcome</code>), et les règles de propriété des ressources s’écrivent explicitement dans vos actions et vos clauses SQL.</li>\n" ++
      "</ul>"}},
    Book.Section{"lifecycle", "Cycle de vie d’une requête", Html.Trusted{
      "<p>Chaque requête HTTP entrante traverse six étapes explicites :</p>\n" ++
      "<ol>\n" ++
      "<li><strong>Fichiers statiques (<code>/static/</code>)</strong> — Servis directement depuis le disque avant le routage, sans session ni requête SQL.</li>\n" ++
      "<li><strong>Routage et méthode</strong> — Généré en interne depuis <code>openapi.yaml</code> et monté via <code>GenRoutes.dispatch</code> dans <code>main.bend</code>. Chemin inconnu → <code>404</code> ; mauvaise méthode → <code>405</code> avec <code>Allow</code>.</li>\n" ++
      "<li><strong>Décodage et contrôle d’accès</strong> — Captures, query, formulaires/JSON, cookies de session (<code>x-bwf-access</code>) et jetons CSRF sont vérifiés avant d’appeler l’action. Une soumission invalide peut renvoyer <code>400</code>, <code>403</code> ou <code>422</code>. Un accès anonyme à une route <code>signed-in</code> redirige vers la connexion.</li>\n" ++
      "<li><strong>Contrôleur</strong> — Une route expose habituellement <code>action</code>. Pour la <a href=\"/fr/chapitres/validation\">validation en cours de saisie</a>, BWF appelle <code>validate</code> si elle existe. Une vérification renvoie du HTML ou du JSON en 200, même si un champ est invalide.</li>\n" ++
      "<li><strong>HTML et CSRF</strong> — Après l’action, BWF encadre la page avec les layouts de sa route et fusionne leurs balises <code>&lt;head&gt;</code>. Les fragments échappent aux layouts. BWF ajoute les jetons CSRF aux formulaires POST locaux et aux mutations htmx.</li>\n" ++
      "<li><strong>Synchronisation en direct (optionnel)</strong> — Les pages enveloppées dans <code>Live.autoRefreshWith</code> enregistrent leur abonnement ; les commits PostgreSQL suivants rejouent le GET et mettent à jour le DOM via <code>/_bwf/live</code>.</li>\n" ++
      "</ol>"}},
    Book.Section{"layout", "Arborescence d’un projet", Html.Trusted{
      "<p>Une application BWF classique (comme <code>examples/canonical/</code>) réunit routage, SQL et HTML dans <code>routes/</code> autour d’un point d’entrée explicite <code>main.bend</code> :</p>\n" ++
      "<pre><code data-language=\"shell\">mon-app/\n" ++
      "├── main.bend             # Démarrage du serveur et GenRoutes.dispatch\n" ++
      "├── openapi.yaml          # Contrat HTTP : routes, schémas, accès, réponses, drapeaux MCP\n" ++
      "├── Config.bend           # Hooks d’interface partagés (ex. rendu des erreurs de champ)\n" ++
      "├── messages.mf2.json     # Catalogue de traductions MessageFormat 2 (optionnel)\n" ++
      "├── Migrations/           # Migrations PostgreSQL ordonnées (001_*.sql, ...)\n" ++
      "├── Model/                # Validation métier Bend pure et utilitaires\n" ++
      "├── components/           # Composants HTML partagés\n" ++
      "│   └── Feed.bend\n" ++
      "├── routes/               # Un fichier .bend par verbe HTTP (SQL + action + HTML en ligne)\n" ++
      "│   ├── layout.bend       # Document HTML partagé\n" ++
      "│   ├── not_found.bend    # Page 404 du site\n" ++
      "│   ├── error.bend        # Page 500 du site\n" ++
      "│   ├── get.bend          # GET /\n" ++
      "│   ├── articles/\n" ++
      "│   │   └── post.bend     # POST /articles\n" ++
      "│   └── article/\n" ++
      "│       └── _slug/\n" ++
      "│           ├── get.bend  # GET /article/{slug}\n" ++
      "│           └── delete.bend # DELETE /article/{slug}\n" ++
      "├── tailwind/             # Point d’entrée Tailwind CSS éditable\n" ++
      "└── static/               # Assets publics servis sous /static/</code></pre>"}},
    Book.Section{"boundaries", "Ce qui est vérifié et à quel moment", Html.Trusted{
      "<p>BWF génère <code>Gen/Types.bend</code> à partir du contrat OpenAPI et de la base migrée, <code>Gen/Routes.bend</code> à partir du contrat et des contrôleurs, et <code>Gen/Messages.bend</code> à partir de <code>messages.mf2.json</code>. Ajoutez <code>/Gen/</code> à <code>.gitignore</code>. Après <code>bwf check</code>, consultez les schémas disponibles dans <code>Gen/Db.openapi.yaml</code>.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Vérification</th><th scope=\"col\">Moment</th><th scope=\"col\">Mécanisme</th></tr></thead><tbody>\n" ++
      "<tr><td>Fichier de route manquant ou orphelin dans <code>routes/</code></td><td>Compilation</td><td>Liaison interne par système de fichiers (<code>import ./Gen/Routes.bend as GenRoutes</code>)</td></tr>\n" ++
      "<tr><td>URL de lien / htmx invalide ou paramètre de mauvais type</td><td>Compilation</td><td><code>url(\"...\")</code> en attributs HTML et expressions Bend</td></tr>\n" ++
      "<tr><td>Champ de formulaire requis manquant ou inconnu</td><td>Compilation</td><td>Vérification des contrôles sur <code>&lt;form method=\"post\" action={url(...)}&gt;</code></td></tr>\n" ++
      "<tr><td>Colonne SQL inconnue, type incompatible, alias manquant</td><td>Compilation</td><td><code>PREPARE</code> PostgreSQL sur le schéma migré</td></tr>\n" ++
      "<tr><td>Statut HTTP non déclaré ou corps HTML/JSON invalide</td><td>Compilation</td><td>Signature dépendante <code>Gen.Handler(op)</code> pour <code>action</code></td></tr>\n" ++
      "<tr><td>Clé de traduction manquante ou mauvais type de variable</td><td>Compilation</td><td>Compilateur <code>.mf2.json</code></td></tr>\n" ++
      "<tr><td>Entrée HTTP mal formée, session expirée, jeton CSRF</td><td>Exécution (routeur)</td><td>Décodeurs générés et gestion de session</td></tr>\n" ++
      "<tr><td>Propriété d’une ressource, panne base, conflit d’unicité</td><td>Exécution (action)</td><td>Clauses SQL et traitement de <code>Sql.Outcome</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"cli", "Commandes CLI essentielles", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Commande</th><th scope=\"col\">Rôle</th></tr></thead><tbody>\n" ++
      "<tr><td><code>bwf dev</code></td><td>Démarre le serveur avec rechargement à chaud et prépare PostgreSQL si nécessaire</td></tr>\n" ++
      "<tr><td><code>bwf sync</code></td><td>Crée les squelettes manquants dans <code>routes/.../&lt;verbe&gt;.bend</code> depuis <code>openapi.yaml</code> avec la signature typée de <code>action</code> et signale les fichiers verbe orphelins</td></tr>\n" ++
      "<tr><td><code>bwf check</code></td><td>Prépare OpenAPI, routes, HTML en ligne, i18n et Typed SQL puis vérifie les types sans produire de binaire</td></tr>\n" ++
      "<tr><td><code>bwf build</code></td><td>Compile le binaire de production (par défaut <code>build/app</code>) et prépare <code>static/</code></td></tr>\n" ++
      "<tr><td><code>bwf migrate</code></td><td>Applique les migrations SQL en attente et installe les triggers Auto Refresh sur <code>DATABASE_URL</code></td></tr>\n" ++
      "<tr><td><code>bwf test</code></td><td>Exécute les tests de l’application dans <code>tests/main.bend</code></td></tr>\n" ++
      "</tbody></table>"}}
  ]}
