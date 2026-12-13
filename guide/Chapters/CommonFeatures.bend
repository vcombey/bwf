import Base
import bend-web-framework@0.1.0.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def authentication_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"authentification", Unit{}}, "Authentication",
    "Hash and verify passwords with Auth, rotate sessions on sign-in with Contract.SignIn, and invalidate sessions on sign-out.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF provides cryptographic password hashing and session-rotation primitives without imposing a fixed <code>users</code> table schema. Your application defines its own account table, login identifiers (email, username, etc.), and signup policy, while BWF enforces session rotation and authenticated handler signatures at the HTTP boundary.</p>\n" ++
      "<p>Password hashing uses salted <code>scrypt</code> through <code>Auth</code>, and sign-in always rotates both the session token and the CSRF token to prevent session fixation.</p>"}},
    Book.Section{"hashing", "Hashing & Verifying Passwords", Html.Trusted{
      "<p>Journal calls <code>Auth.hash</code> only in the final registration action. <code>GenApi.encode_NewPassword</code> extracts the checked string. <code>store_account</code> handles the result before insertion.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.Context, account: GenApi.Registration) -&gt; IO(GenApi.RegisterResult(Error)):\n" ++
      "  GenApi.Registration{name,email,password} = account\n" ++
      "  do IO&lt;GenApi.RegisterResult(Error)&gt;:\n" ++
      "    hash : Result&lt;&amp;1,&amp;1,U32 &amp; String,String&gt; &lt;- Auth.hash(GenApi.encode_NewPassword(password))\n" ++
      "    store_account(hash,context,GenApi.encode_AccountUsername(name),GenApi.encode_Email(email))</code></pre>\n" ++
      "<p>During login, normalize the identifier, fetch the stored verifier with Typed SQL, and verify with <code>Auth.verify</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.Context, input: GenApi.Credentials) -&gt; IO(GenApi.LoginResponse):\n" ++
      "  GenApi.Credentials{raw_email, password} = input\n" ++
      "  email = Validation.normalize_email(raw_email)\n" ++
      "  do IO&lt;GenApi.LoginResponse&gt;:\n" ++
      "    user &lt;- sql \"\"\"\n" ++
      "      SELECT id, password_hash\n" ++
      "      FROM users\n" ++
      "      WHERE email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    match user:\n" ++
      "      case Fail{_}: return GenApi.Login500{\"Request failed\"}\n" ++
      "      case Done{None{}}: return GenApi.Login401{\"Invalid credentials\"}\n" ++
      "      case Done{Some{(id, hash)}}:\n" ++
      "        ok : Bool &lt;- Auth.verify(password, hash)\n" ++
      "        authenticated(ok, context, id)</code></pre>"}},
    Book.Section{"signin", "Signing In & Rotating the Session", Html.Trusted{
      "<p>Login and registration routes must declare <code>x-bwf-access: session</code> so the form carries a valid CSRF token before authentication. Once credentials pass, return <code>Contract.SignIn</code> inside a <code>303</code> redirect response:</p>\n" ++
      "<pre><code data-language=\"bend\">def authenticated(ok: Bool, context: Controller.Context, user: Sql.Id&lt;\"users\"&gt;) -&gt; IO(GenApi.LoginResponse):\n" ++
      "  match ok:\n" ++
      "    case False{}:\n" ++
      "      do IO&lt;GenApi.LoginResponse&gt;:\n" ++
      "        return GenApi.Login401{\"Invalid credentials\"}\n" ++
      "    case True{}:\n" ++
      "      Sql.Id{id} = user\n" ++
      "      do IO&lt;GenApi.LoginResponse&gt;:\n" ++
      "        return GenApi.Login303{Contract.SignIn{context, id, GenApi.target_home(None{}, None{}, None{})}}</code></pre>\n" ++
      "<p><code>Contract.SignIn</code> replaces the anonymous session row in <code>bwf_sessions</code> with a fresh token bound to <code>id</code>, rotates the CSRF token, sets the <code>Set-Cookie</code> header, and redirects the browser to the typed GET target.</p>"}},
    Book.Section{"signout", "Signing Out", Html.Trusted{
      "<p>Declare logout as a <code>POST</code> operation (never <code>GET</code>, so links or prefetches cannot log users out) with <code>x-bwf-access: session</code> or <code>signed-in</code>, and return <code>Contract.SignOut</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">GenApi.Logout303{Contract.SignOut{context, GenApi.target_home(None{}, None{}, None{})}}</code></pre>\n" ++
      "<p><code>Contract.SignOut</code> deletes the server-side session row from <code>bwf_sessions</code> and expires the browser cookie immediately.</p>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>User stays logged out right after <code>Contract.SignIn</code></h3>\n" ++
      "<p>If testing over plain HTTP on <code>127.0.0.1</code>, ensure <code>secure_cookies</code> in <code>Controller.Config</code> is <code>False{}</code>. Browsers drop cookies marked <code>Secure</code> on non-HTTPS origins.</p>"}}
  ]}

def authentication_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"authentification", Unit{}}, "Authentification",
    "Hacher et vérifier les mots de passe avec Auth, faire tourner la session à la connexion avec Contract.SignIn et détruire la session à la déconnexion.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF fournit les primitives cryptographiques de mot de passe et de rotation de session sans imposer un schéma de table <code>users</code> figé. Votre application définit ses tables, ses identifiants de connexion (e-mail, pseudo…) et ses règles d’inscription, tandis que BWF garantit la rotation de session et les signatures des contrôleurs authentifiés.</p>\n" ++
      "<p>Le hachage utilise <code>scrypt</code> salé via <code>Auth</code>, et la connexion remplace toujours le jeton de session ainsi que le jeton CSRF pour empêcher toute fixation de session.</p>"}},
    Book.Section{"hashing", "Hacher et vérifier les mots de passe", Html.Trusted{
      "<p>Journal appelle <code>Auth.hash</code> uniquement dans l’action finale d’inscription. <code>GenApi.encode_NewPassword</code> extrait la chaîne vérifiée. <code>store_account</code> traite le résultat avant l’insertion.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.Context, account: GenApi.Registration) -&gt; IO(GenApi.RegisterResult(Error)):\n" ++
      "  GenApi.Registration{name,email,password} = account\n" ++
      "  do IO&lt;GenApi.RegisterResult(Error)&gt;:\n" ++
      "    hash : Result&lt;&amp;1,&amp;1,U32 &amp; String,String&gt; &lt;- Auth.hash(GenApi.encode_NewPassword(password))\n" ++
      "    store_account(hash,context,GenApi.encode_AccountUsername(name),GenApi.encode_Email(email))</code></pre>\n" ++
      "<p>À la connexion, normalisez l’identifiant, lisez l’empreinte avec Typed SQL et comparez-la avec <code>Auth.verify</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.Context, input: GenApi.Credentials) -&gt; IO(GenApi.LoginResponse):\n" ++
      "  GenApi.Credentials{raw_email, password} = input\n" ++
      "  email = Validation.normalize_email(raw_email)\n" ++
      "  do IO&lt;GenApi.LoginResponse&gt;:\n" ++
      "    user &lt;- sql \"\"\"\n" ++
      "      SELECT id, password_hash\n" ++
      "      FROM users\n" ++
      "      WHERE email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    match user:\n" ++
      "      case Fail{_}: return GenApi.Login500{\"Request failed\"}\n" ++
      "      case Done{None{}}: return GenApi.Login401{\"Identifiants invalides\"}\n" ++
      "      case Done{Some{(id, hash)}}:\n" ++
      "        ok : Bool &lt;- Auth.verify(password, hash)\n" ++
      "        authenticated(ok, context, id)</code></pre>"}},
    Book.Section{"signin", "Connexion et rotation de session", Html.Trusted{
      "<p>Les routes de connexion et d’inscription doivent déclarer <code>x-bwf-access: session</code> afin que le formulaire dispose d’un jeton CSRF avant l’authentification. Une fois les identifiants vérifiés, renvoyez <code>Contract.SignIn</code> dans une redirection <code>303</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def authenticated(ok: Bool, context: Controller.Context, user: Sql.Id&lt;\"users\"&gt;) -&gt; IO(GenApi.LoginResponse):\n" ++
      "  match ok:\n" ++
      "    case False{}:\n" ++
      "      do IO&lt;GenApi.LoginResponse&gt;:\n" ++
      "        return GenApi.Login401{\"Identifiants invalides\"}\n" ++
      "    case True{}:\n" ++
      "      Sql.Id{id} = user\n" ++
      "      do IO&lt;GenApi.LoginResponse&gt;:\n" ++
      "        return GenApi.Login303{Contract.SignIn{context, id, GenApi.target_home(None{}, None{}, None{})}}</code></pre>\n" ++
      "<p><code>Contract.SignIn</code> remplace la ligne de session anonyme dans <code>bwf_sessions</code> par un nouveau jeton lié à <code>id</code>, fait tourner le jeton CSRF, envoie l’en-tête <code>Set-Cookie</code> et redirige vers la destination GET typée.</p>"}},
    Book.Section{"signout", "Déconnexion", Html.Trusted{
      "<p>Déclarez la déconnexion en <code>POST</code> (jamais en <code>GET</code>, pour éviter qu’un lien ou un préchargement déconnecte l’utilisateur) avec <code>x-bwf-access: session</code> ou <code>signed-in</code>, puis renvoyez <code>Contract.SignOut</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">GenApi.Logout303{Contract.SignOut{context, GenApi.target_home(None{}, None{}, None{})}}</code></pre>\n" ++
      "<p><code>Contract.SignOut</code> supprime la session serveur dans <code>bwf_sessions</code> et expire immédiatement le cookie navigateur.</p>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>L’utilisateur reste déconnecté juste après <code>Contract.SignIn</code></h3>\n" ++
      "<p>En développement HTTP sur <code>127.0.0.1</code>, vérifiez que <code>secure_cookies</code> vaut <code>False{}</code> dans <code>Controller.Config</code>. Les navigateurs ignorent un cookie marqué <code>Secure</code> en HTTP non chiffré.</p>"}}
  ]}

def authorization_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"autorisation", Unit{}}, "Authorization",
    "Separate route-level authentication from resource-level ownership and enforce write permissions atomically inside SQL statements.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF distinguishes two separate questions:</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Authentication (route boundary):</strong> declared with <code>x-bwf-access: signed-in</code> in <code>openapi.yaml</code>. The router verifies the session cookie and gives your action a typed <code>Controller.SignedIn</code> value.</li>\n" ++
      "<li><strong>Authorization (resource policy):</strong> enforced explicitly by your action using the authenticated actor ID from <code>Controller.SignedIn</code>. Hiding an “Edit” button in HTML is only a UI convenience — the write action itself always enforces ownership.</li>\n" ++
      "</ul>"}},
    Book.Section{"actor", "Reading the Authenticated Actor", Html.Trusted{
      "<p>Always derive the actor from <code>Controller.SignedIn</code>, never from a form field or URL capture supplied by the client:</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.SignedIn{_, raw_user, _} = context\n" ++
      "+author = {Sql.Id{raw_user} : Sql.Id&lt;\"users\"&gt;}\n" ++
      "\n" ++
      "# Or via the helper:\n" ++
      "actor_id = Controller.signed_in_user(context)</code></pre>"}},
    Book.Section{"sql-write", "Enforcing Ownership at the SQL Write Boundary", Html.Trusted{
      "<p>Instead of running a separate <code>SELECT</code> to check ownership before an <code>UPDATE</code> or <code>DELETE</code> (which creates a race window), put both the resource identifier and the actor predicate directly in the write statement:</p>\n" ++
      "<pre><code data-language=\"typedsql\">updated &lt;- sql \"\"\"\n" ++
      "  UPDATE articles\n" ++
      "  SET title = ${title},\n" ++
      "      description = ${description},\n" ++
      "      body = ${body},\n" ++
      "      updated_at = now()\n" ++
      "  WHERE slug = ${slug}\n" ++
      "    AND author_id = ${author}\n" ++
      "  RETURNING slug\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Because <code>RETURNING slug</code> yields <code>Maybe&lt;&amp;2, String&gt;</code>, you handle both “not found” and “not owned” in one atomic step:</p>\n" ++
      "<pre><code data-language=\"bend\">match updated:\n" ++
      "  case Done{Some{saved}}: GenApi.ArticleWrite303{Contract.To{GenApi.target_article(saved)}}\n" ++
      "  case Done{None{}}:      GenApi.ArticleWrite404{\"Article not found or not owned by you\"}\n" ++
      "  case Fail{_}:           GenApi.ArticleWrite500{\"Request failed\"}</code></pre>"}},
    Book.Section{"disclosure", "Choosing Between 403 and 404", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Policy</th><th scope=\"col\">Status</th><th scope=\"col\">When to use</th></tr></thead><tbody>\n" ++
      "<tr><td><strong>Non-disclosure</strong></td><td><code>404 Not Found</code></td><td>Private resources where confirming existence to unauthorized callers leaks information</td></tr>\n" ++
      "<tr><td><strong>Explicit denial</strong></td><td><code>403 Forbidden</code></td><td>Public resources (like a published article) where the user can see the item exists but lacks edit permission</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"testing", "Testing Authorization Rules", Html.Trusted{
      "<p>Always test protected endpoints with two real sessions (owner and non-owner), each carrying its own cookie and CSRF token. Assert both the HTTP status code and that the database row remained unchanged after the disallowed request.</p>"}}
  ]}

def authorization_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"autorisation", Unit{}}, "Autorisation",
    "Distinguer l’authentification sur la route de la propriété d’une ressource et appliquer les droits d’écriture atomiquement dans SQL.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF sépare clairement deux questions distinctes :</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Authentification (frontière HTTP) :</strong> déclarée via <code>x-bwf-access: signed-in</code> dans <code>openapi.yaml</code>. Le routeur vérifie le cookie de session et fournit un <code>Controller.SignedIn</code> typé à votre action.</li>\n" ++
      "<li><strong>Autorisation (politique sur la ressource) :</strong> appliquée explicitement par votre action à partir de l’identifiant porté par <code>Controller.SignedIn</code>. Masquer un bouton « Modifier » dans une vue HTML n’est qu’une commodité d’interface : c’est toujours l’action d’écriture qui applique la règle.</li>\n" ++
      "</ul>"}},
    Book.Section{"actor", "Lire l’identité de l’acteur connecté", Html.Trusted{
      "<p>Tirez toujours l’identifiant de l’acteur depuis <code>Controller.SignedIn</code>, jamais depuis un champ de formulaire ou un segment d’URL fourni par le client :</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.SignedIn{_, raw_user, _} = context\n" ++
      "+author = {Sql.Id{raw_user} : Sql.Id&lt;\"users\"&gt;}\n" ++
      "\n" ++
      "# Ou via le helper :\n" ++
      "actor_id = Controller.signed_in_user(context)</code></pre>"}},
    Book.Section{"sql-write", "Appliquer les droits directement dans l’écriture SQL", Html.Trusted{
      "<p>Plutôt que d’effectuer un <code>SELECT</code> préalable puis un <code>UPDATE</code> ou <code>DELETE</code> (ce qui laisse une fenêtre de concurrence), placez l’identifiant de la ressource et celui de l’acteur dans la même requête d’écriture :</p>\n" ++
      "<pre><code data-language=\"typedsql\">updated &lt;- sql \"\"\"\n" ++
      "  UPDATE articles\n" ++
      "  SET title = ${title},\n" ++
      "      description = ${description},\n" ++
      "      body = ${body},\n" ++
      "      updated_at = now()\n" ++
      "  WHERE slug = ${slug}\n" ++
      "    AND author_id = ${author}\n" ++
      "  RETURNING slug\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Comme <code>RETURNING slug</code> renvoie <code>Maybe&lt;&amp;2, String&gt;</code>, les cas « introuvable » et « non autorisé » sont traités en une seule opération atomique :</p>\n" ++
      "<pre><code data-language=\"bend\">match updated:\n" ++
      "  case Done{Some{saved}}: GenApi.ArticleWrite303{Contract.To{GenApi.target_article(saved)}}\n" ++
      "  case Done{None{}}:      GenApi.ArticleWrite404{\"Article introuvable ou non autorisé\"}\n" ++
      "  case Fail{_}:           GenApi.ArticleWrite500{\"Request failed\"}</code></pre>"}},
    Book.Section{"disclosure", "Choisir entre 403 et 404", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Politique</th><th scope=\"col\">Statut</th><th scope=\"col\">Cas d’usage</th></tr></thead><tbody>\n" ++
      "<tr><td><strong>Non-divulgation</strong></td><td><code>404 Not Found</code></td><td>Ressources privées dont confirmer l’existence à un tiers constitue déjà une fuite d’information</td></tr>\n" ++
      "<tr><td><strong>Refus explicite</strong></td><td><code>403 Forbidden</code></td><td>Ressources publiques (ex. article publié) dont l’existence est connue, mais dont l’édition est réservée</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"testing", "Tester les règles d’autorisation", Html.Trusted{
      "<p>Testez toujours chaque écriture protégée avec deux sessions distinctes (auteur et autre utilisateur), chacune munie de son propre cookie et jeton CSRF. Vérifiez à la fois le statut HTTP et le fait que la ligne en base n’a pas changé après la tentative refusée.</p>"}}
  ]}

def json_api_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"json", Unit{}}, "JSON API & MCP",
    "Generate typed JSON decoders and encoders from OpenAPI, negotiate HTML and JSON on one URL, serve Swagger UI, and expose operations as MCP tools.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>Because BWF already compiles <code>openapi.yaml</code> into Bend types, building a JSON API or exposing endpoints to AI agents via MCP requires no second schema layer or manual serialization code. The same contract generates JSON codecs, Swagger UI, and optional Streamable HTTP MCP tools that call the exact same controllers and auth checks.</p>"}},
    Book.Section{"schemas", "Declaring JSON Request & Response Schemas", Html.Trusted{
      "<p>Define schemas in OpenAPI 3.0 or 3.1. BWF generates decoders for incoming JSON and encoders preserving exact public field names:</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  schemas:\n" ++
      "    PublishedArticle:\n" ++
      "      type: object\n" ++
      "      additionalProperties: false\n" ++
      "      required: [slug]\n" ++
      "      properties:\n" ++
      "        slug: { type: string }\n" ++
      "        subtitle: { type: [string, \"null\"] }</code></pre>\n" ++
      "<ul>\n" ++
      "<li><strong>Omission vs <code>null</code>:</strong> optional nullable fields preserve the distinction between an omitted key (<code>{}</code>), explicit <code>null</code> (<code>{\"subtitle\": null}</code>), and a string value.</li>\n" ++
      "<li><strong>Exact numbers &amp; enums:</strong> decimal codecs preserve representation without floating-point drift; enum encoders emit original public labels.</li>\n" ++
      "<li><strong>Response safety:</strong> each response constructor pairs a status code with its exact schema type (e.g. <code>GenApi.ArticlePublication201{GenApi.PublishedArticle{slug}}</code>).</li>\n" ++
      "</ul>"}},
    Book.Section{"negotiation", "Content Negotiation (HTML + JSON on One Route)", Html.Trusted{
      "<p>An operation can declare both <code>text/html</code> and <code>application/json</code> responses on the same URL. BWF inspects the <code>Accept</code> header before calling your action, sets <code>Vary: Accept</code>, and passes <code>format: Accept.Representation</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def created(format: Accept.Representation, result: Sql.Outcome(GenApi.ArticleSlug)) -&gt; GenApi.ArticlePublicationResponse&lt;format&gt;:\n" ++
      "  match format result:\n" ++
      "    case Accept.Json{} Done{slug}: GenApi.ArticlePublication201{GenApi.PublishedArticle{GenApi.encode_ArticleSlug(slug)}}\n" ++
      "    case Accept.Html{} Done{slug}: GenApi.ArticlePublication303{Contract.To{GenApi.target_article(slug)}}\n" ++
      "    case _ Fail{_}:                GenApi.ArticlePublication500{\"Request failed\"}</code></pre>\n" ++
      "<p>Browsers receive HTML pages and 303 redirects; API clients sending <code>Accept: application/json</code> receive typed JSON.</p>"}},
    Book.Section{"swagger", "Publishing the OpenAPI Document & Swagger UI", Html.Trusted{
      "<p>Your compiled contract is available at runtime as <code>GenApi.document_json()</code>, so published docs can never drift from the running binary. BWF also ships <code>SwaggerUi</code> to render interactive documentation directly from that contract.</p>"}},
    Book.Section{"mcp", "Exposing Operations as MCP Tools (x-bwf-mcp)", Html.Trusted{
      "<p>Add <code>x-bwf-mcp: true</code> to any OpenAPI operation that declares a JSON success response:</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /articles:\n" ++
      "    post:\n" ++
      "      operationId: createArticle\n" ++
      "      summary: Publish a new article\n" ++
      "      x-bwf-access: signed-in\n" ++
      "      x-bwf-mcp: true</code></pre>\n" ++
      "<p>When you mount your routes via <code>import ./Gen/Routes.bend as GenRoutes</code> in <code>main.bend</code>, <code>GenRoutes.endpoints()</code> automatically mounts <code>/mcp</code> ahead of the HTTP routes whenever any operation declares <code>x-bwf-mcp: true</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">Router.dispatch(\n" ++
      "  ~layout,\n" ++
      "  GenRoutes.endpoints(),\n" ++
      "  config, request)</code></pre>\n" ++
      "<p>(If you assemble an OpenAPI router manually without <code>import Gen/Routes.bend</code>, prepend <code>GenApi.mount_mcp(~handler) &lt;&gt; GenApi.mount(~handler)</code>.)</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Endpoint &amp; protocol:</strong> Streamable HTTP at <code>/mcp</code> (revision <code>2025-06-18</code>).</li>\n" ++
      "<li><strong>Tool mapping:</strong> tool name = <code>operationId</code>; description = <code>summary</code> (falling back to <code>description</code>). Path, query, and header parameters sit at top level in tool arguments; request body lives under <code>arguments.body</code>.</li>\n" ++
      "<li><strong>Security:</strong> MCP calls enforce the exact same <code>x-bwf-access</code>, <code>Cookie</code> session, and <code>X-CSRF-Token</code> checks as HTTP requests, and reject requests carrying a browser <code>Origin</code> header.</li>\n" ++
      "</ul>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3><code>bwf check</code> rejects an operation marked <code>x-bwf-mcp: true</code></h3>\n" ++
      "<p>MCP tools require a JSON success response and non-colliding parameter names (e.g. a path parameter and a query parameter cannot share the same name, nor conflict with <code>body</code>).</p>\n" ++
      "<h3>Unsupported OpenAPI constructs</h3>\n" ++
      "<p>External remote <code>$ref</code> URLs, multipart file uploads, recursive schema cycles, and ambiguous untagged <code>oneOf</code>/<code>anyOf</code> object unions are rejected at build time. Use a tagged discriminator field or explicit local schemas.</p>"}}
  ]}

def json_api_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"json", Unit{}}, "API JSON et MCP",
    "Générer des codecs JSON typés depuis OpenAPI, négocier HTML et JSON sur une même URL, publier Swagger UI et exposer des opérations en outils MCP.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Comme BWF compile déjà <code>openapi.yaml</code> en types Bend, exposer une API JSON ou des outils MCP pour des agents IA ne demande ni second schéma ni sérialisation manuelle. Le même contrat génère les codecs JSON, Swagger UI et un serveur MCP Streamable HTTP qui appelle exactement les mêmes contrôleurs et vérifications d’accès.</p>"}},
    Book.Section{"schemas", "Déclarer des schémas JSON", Html.Trusted{
      "<p>Définissez vos schémas en OpenAPI 3.0 ou 3.1. BWF génère les décodeurs entrants et les encodeurs en conservant les noms de champs publics :</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  schemas:\n" ++
      "    PublishedArticle:\n" ++
      "      type: object\n" ++
      "      additionalProperties: false\n" ++
      "      required: [slug]\n" ++
      "      properties:\n" ++
      "        slug: { type: string }\n" ++
      "        subtitle: { type: [string, \"null\"] }</code></pre>\n" ++
      "<ul>\n" ++
      "<li><strong>Omission vs <code>null</code> :</strong> un champ facultatif nullable distingue la clé absente (<code>{}</code>), le <code>null</code> explicite (<code>{\"subtitle\": null}</code>) et une valeur présente.</li>\n" ++
      "<li><strong>Nombres exacts et enums :</strong> les décimaux conservent leur représentation exacte sans flottants ; les enums émettent leurs libellés publics d’origine.</li>\n" ++
      "<li><strong>Sûreté des réponses :</strong> chaque constructeur de réponse lie le code HTTP au type exact du corps (ex. <code>GenApi.ArticlePublication201{GenApi.PublishedArticle{slug}}</code>).</li>\n" ++
      "</ul>"}},
    Book.Section{"negotiation", "Négociation de contenu (HTML + JSON sur une route)", Html.Trusted{
      "<p>Une même opération peut déclarer <code>text/html</code> et <code>application/json</code>. BWF lit l’en-tête <code>Accept</code> avant d’appeler l’action, ajoute <code>Vary: Accept</code> et transmet <code>format: Accept.Representation</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def created(format: Accept.Representation, result: Sql.Outcome(GenApi.ArticleSlug)) -&gt; GenApi.ArticlePublicationResponse&lt;format&gt;:\n" ++
      "  match format result:\n" ++
      "    case Accept.Json{} Done{slug}: GenApi.ArticlePublication201{GenApi.PublishedArticle{GenApi.encode_ArticleSlug(slug)}}\n" ++
      "    case Accept.Html{} Done{slug}: GenApi.ArticlePublication303{Contract.To{GenApi.target_article(slug)}}\n" ++
      "    case _ Fail{_}:                GenApi.ArticlePublication500{\"Request failed\"}</code></pre>\n" ++
      "<p>Les navigateurs reçoivent des pages HTML et redirections 303 ; les clients API envoyant <code>Accept: application/json</code> reçoivent le JSON typé.</p>"}},
    Book.Section{"swagger", "Publier le contrat OpenAPI et Swagger UI", Html.Trusted{
      "<p>Le contrat compilé reste accessible à l’exécution via <code>GenApi.document_json()</code>, garantissant que la documentation publiée ne diverge jamais du binaire. BWF inclut aussi <code>SwaggerUi</code> pour afficher la documentation interactive directement depuis ce contrat.</p>"}},
    Book.Section{"mcp", "Exposer des opérations en outils MCP (x-bwf-mcp)", Html.Trusted{
      "<p>Ajoutez <code>x-bwf-mcp: true</code> à toute opération OpenAPI déclarant un succès JSON :</p>\n" ++
      "<pre><code data-language=\"yaml\">paths:\n" ++
      "  /articles:\n" ++
      "    post:\n" ++
      "      operationId: createArticle\n" ++
      "      summary: Publier un nouvel article\n" ++
      "      x-bwf-access: signed-in\n" ++
      "      x-bwf-mcp: true</code></pre>\n" ++
      "<p>Lorsque vous montez vos routes via <code>import ./Gen/Routes.bend as GenRoutes</code> dans <code>main.bend</code>, <code>GenRoutes.endpoints()</code> monte automatiquement <code>/mcp</code> devant les routes HTTP dès qu’une opération déclare <code>x-bwf-mcp: true</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">Router.dispatch(\n" ++
      "  ~layout,\n" ++
      "  GenRoutes.endpoints(),\n" ++
      "  config, request)</code></pre>\n" ++
      "<p>(Si vous assemblez un routeur OpenAPI manuellement sans <code>import Gen/Routes.bend</code>, utilisez <code>GenApi.mount_mcp(~handler) &lt;&gt; GenApi.mount(~handler)</code>.)</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Point d’entrée et protocole :</strong> Streamable HTTP sur <code>/mcp</code> (révision <code>2025-06-18</code>).</li>\n" ++
      "<li><strong>Correspondance :</strong> nom d’outil = <code>operationId</code> ; description = <code>summary</code> (ou <code>description</code>). Les paramètres de chemin, query et en-tête sont au premier niveau ; le corps de requête est sous <code>arguments.body</code>.</li>\n" ++
      "<li><strong>Sécurité :</strong> MCP applique exactement les mêmes contrôles <code>x-bwf-access</code>, <code>Cookie</code> et <code>X-CSRF-Token</code> que HTTP, et refuse toute requête portant un en-tête <code>Origin</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3><code>bwf check</code> refuse une opération marquée <code>x-bwf-mcp: true</code></h3>\n" ++
      "<p>Un outil MCP exige un succès JSON et des noms de paramètres distincts (pas de collision entre chemin, query et <code>body</code>).</p>\n" ++
      "<h3>Constructions OpenAPI non prises en charge</h3>\n" ++
      "<p>Les <code>$ref</code> distants, l’upload multipart, les cycles récursifs et les unions d’objets non discriminées sont refusés à la compilation. Utilisez un champ discriminant explicite et des schémas locaux.</p>"}}
  ]}

def sessions_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"sessions", Unit{}}, "Session",
    "Understand BWF’s server-side PostgreSQL sessions, cookie flags, CSRF binding, and operation-level access policies.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF stores sessions server-side in PostgreSQL (<code>bwf_sessions</code>) and sends only an opaque session token in an <code>HttpOnly</code> cookie. Keeping session state in PostgreSQL means logout and revocation take effect immediately on the server without waiting for a client cookie or stateless JWT to expire.</p>\n" ++
      "<p>Because <code>x-bwf-access</code> is declared per OpenAPI operation, public endpoints never touch the session table or set cookies unless a route actually needs them.</p>"}},
    Book.Section{"table", "The bwf_sessions Table", Html.Trusted{
      "<p>Include the session table in your application’s SQL migrations:</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE bwf_sessions (\n" ++
      "  token text PRIMARY KEY,\n" ++
      "  csrf text NOT NULL,\n" ++
      "  user_id text REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  expires_at timestamptz NOT NULL\n" ++
      ");\n" ++
      "CREATE INDEX ON bwf_sessions(expires_at);</code></pre>\n" ++
      "<ul>\n" ++
      "<li>An anonymous session (created for login/register forms) has <code>user_id IS NULL</code> and still holds a <code>csrf</code> token.</li>\n" ++
      "<li>Signing in creates a new row with <code>user_id</code> populated and deletes the old anonymous token.</li>\n" ++
      "<li>Deleting a user cascades to <code>bwf_sessions</code>, invalidating all active sessions for that account.</li>\n" ++
      "</ul>"}},
    Book.Section{"access-levels", "Choosing the Right x-bwf-access Level", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Level</th><th scope=\"col\">Creates session?</th><th scope=\"col\">Reads cookie?</th><th scope=\"col\">Best for</th></tr></thead><tbody>\n" ++
      "<tr><td><code>public</code></td><td>No</td><td>No</td><td>Health checks, OpenAPI/Swagger, purely public APIs</td></tr>\n" ++
      "<tr><td><code>visitor</code></td><td>No</td><td>Yes (optional)</td><td>Public feeds &amp; articles personalized if signed in</td></tr>\n" ++
      "<tr><td><code>session</code></td><td>Yes (if absent)</td><td>Yes</td><td>Login &amp; registration pages needing CSRF protection</td></tr>\n" ++
      "<tr><td><code>signed-in</code></td><td>Redirects to login</td><td>Yes (required)</td><td>Protected pages, settings, and write endpoints</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"config", "Cookie Security & Configuration", Html.Trusted{
      "<p>Configure session cookie behavior in <code>Controller.Config</code> at startup:</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.Config{\n" ++
      "  database,       # PostgreSQL connection string\n" ++
      "  \"/login\",       # login_path for signed-in redirects\n" ++
      "  True{}          # secure_cookies: True{} behind HTTPS, False{} on local HTTP\n" ++
      "}</code></pre>\n" ++
      "<p>When an htmx request hits a <code>signed-in</code> route without a valid session, BWF responds with <code>HX-Location</code> to <code>login_path</code> so the browser opens the login page in the page body via HTMX.</p>"}}
  ]}

def sessions_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"sessions", Unit{}}, "Sessions",
    "Fonctionnement des sessions serveur PostgreSQL, options de cookies, liaison CSRF et choix du niveau x-bwf-access.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF stocke les sessions côté serveur dans PostgreSQL (<code>bwf_sessions</code>) et n’envoie au navigateur qu’un jeton opaque dans un cookie <code>HttpOnly</code>. La déconnexion et la révocation prennent donc effet immédiatement côté serveur, sans attendre l’expiration d’un cookie ou d’un JWT.</p>\n" ++
      "<p>Comme <code>x-bwf-access</code> se déclare par opération OpenAPI, les routes publiques ne créent jamais de session inutile et ne touchent pas à la table des sessions.</p>"}},
    Book.Section{"table", "La table bwf_sessions", Html.Trusted{
      "<p>Déclarez la table de sessions dans vos migrations SQL :</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE bwf_sessions (\n" ++
      "  token text PRIMARY KEY,\n" ++
      "  csrf text NOT NULL,\n" ++
      "  user_id text REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  expires_at timestamptz NOT NULL\n" ++
      ");\n" ++
      "CREATE INDEX ON bwf_sessions(expires_at);</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Une session anonyme (pour les formulaires de connexion/inscription) a <code>user_id IS NULL</code> mais porte déjà un jeton <code>csrf</code>.</li>\n" ++
      "<li>La connexion crée une nouvelle ligne avec <code>user_id</code> renseigné et supprime l’ancien jeton anonyme.</li>\n" ++
      "<li>Supprimer un utilisateur détruit ses sessions en cascade via <code>ON DELETE CASCADE</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"access-levels", "Choisir le bon niveau x-bwf-access", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Niveau</th><th scope=\"col\">Crée une session ?</th><th scope=\"col\">Lit le cookie ?</th><th scope=\"col\">Cas d’usage</th></tr></thead><tbody>\n" ++
      "<tr><td><code>public</code></td><td>Non</td><td>Non</td><td>Sondes de santé, Swagger/OpenAPI, API purement publiques</td></tr>\n" ++
      "<tr><td><code>visitor</code></td><td>Non</td><td>Oui (optionnel)</td><td>Flux et articles publics personnalisés si connecté</td></tr>\n" ++
      "<tr><td><code>session</code></td><td>Oui (si absente)</td><td>Oui</td><td>Pages de connexion et d’inscription nécessitant CSRF</td></tr>\n" ++
      "<tr><td><code>signed-in</code></td><td>Redirige vers login</td><td>Oui (obligatoire)</td><td>Pages protégées, paramètres et actions d’écriture</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"config", "Sécurité des cookies et configuration", Html.Trusted{
      "<p>Configurez les cookies de session dans <code>Controller.Config</code> au démarrage :</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.Config{\n" ++
      "  database,       # Chaîne de connexion PostgreSQL\n" ++
      "  \"/login\",       # login_path pour les redirections signed-in\n" ++
      "  True{}          # secure_cookies : True{} derrière HTTPS, False{} en HTTP local\n" ++
      "}</code></pre>\n" ++
      "<p>Si une requête htmx appelle une route <code>signed-in</code> sans session valide, BWF renvoie <code>HX-Location</code> vers <code>login_path</code> afin d’ouvrir la page de connexion dans le corps de la page via HTMX.</p>"}}
  ]}
