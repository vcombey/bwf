import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def authentication_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"authentification", Unit{}}, "Authentication",
    "Hash and verify passwords with Auth, rotate sessions on sign-in with Contract.SignIn, and invalidate sessions on sign-out.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF provides cryptographic password hashing and session-rotation primitives without imposing a fixed <code>users</code> table schema. Your application defines its own account table, login identifiers (email, username, etc.), and signup policy, while BWF enforces session rotation and authenticated handler signatures at the HTTP boundary.</p>\n" ++
      "<p>Password hashing uses salted <code>scrypt</code> through <code>Auth</code>, and sign-in always rotates both the session token and the CSRF token to prevent session fixation.</p>"}},
    Book.Section{"hashing", "Hashing & Verifying Passwords", Html.Trusted{
      "<p>Journal calls <code>Auth.hash_password</code> only in the final registration action. <code>Gen.encode_NewPassword</code> extracts the checked string. <code>store_account</code> handles the result before insertion.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.Context, account: Gen.Registration) -&gt; IO(Gen.RegisterResult(Account.BusinessError)):\n" ++
      "  Gen.Registration{name, email, password} = account\n" ++
      "  do IO&lt;Gen.RegisterResult(Account.BusinessError)&gt;:\n" ++
      "    hash : Result&lt;&amp;1, &amp;1, U32 &amp; String, Auth.PasswordHash&gt; &lt;- Auth.hash_password(Auth.Password{Gen.encode_NewPassword(password)})\n" ++
      "    store_account(hash, context, name, email)</code></pre>\n" ++
      "<p>Only the final submission looks up the account and checks the password. A preview checks the OpenAPI constraints without signing anyone in.</p>\n" ++
      "<pre><code data-language=\"typedsql\">def action(context: Controller.Context, input: Gen.Credentials) -&gt; IO(Gen.LoginResult(Login.BusinessError)):\n" ++
      "  Gen.Credentials{address, password} = input\n" ++
      "  email = {Gen.UserEmail{Validation.normalize_email(Gen.encode_Email(address)), Unit{}} : Gen.UserEmail}\n" ++
      "  do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "    row &lt;- sql \"\"\"\n" ++
      "      SELECT id, password_hash FROM users WHERE email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    verify(context, Auth.Password{Gen.encode_CredentialsPassword(password)}, row)</code></pre>\n" ++
      "<pre><code data-language=\"bend\">def verify(context: Controller.Context, password: Auth.Password,\n" ++
      "           row: Sql.Outcome(Maybe&lt;&amp;2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)&gt;)) -&gt; IO(Gen.LoginResult(Login.BusinessError)):\n" ++
      "  match row:\n" ++
      "    case Fail{_}:\n" ++
      "      do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "        return Done{Gen.Login500{}}\n" ++
      "    case Done{None{}}:\n" ++
      "      do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "        return invalid_credentials()\n" ++
      "    case Done{Some{(id, Gen.UserPasswordHash{hash, _})}}:\n" ++
      "      do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "        ok : Bool &lt;- Auth.verify_stored(password, Auth.decode_hash(hash))\n" ++
      "        return authenticated(ok, context, id)</code></pre>\n" ++
      "<p>An unknown email and a wrong password both return HTTP 422 with <code>invalid_credentials</code> on the <code>password</code> field. A database error returns 500.</p>"}},
    Book.Section{"signin", "Signing In & Rotating the Session", Html.Trusted{
      "<p>Use <code>Controller.Context</code> in login and registration actions so the form carries a valid CSRF token before authentication. Once credentials pass, return <code>Contract.SignIn</code> inside a <code>303</code> redirect response:</p>\n" ++
      "<pre><code data-language=\"bend\">def invalid_credentials() -&gt; Gen.LoginResult(Login.BusinessError):\n" ++
      "  Fail{Form.Business{Gen.CredentialsFieldPassword{}, Login.InvalidCredentials{}}}\n" ++
      "\n" ++
      "def authenticated(ok: Bool, context: Controller.Context, user: Gen.UserId) -&gt; Gen.LoginResult(Login.BusinessError):\n" ++
      "  match ok:\n" ++
      "    case False{}: invalid_credentials()\n" ++
      "    case True{}: Done{Gen.Login303{Contract.SignIn{context, user, url(\"/\")}}}</code></pre>\n" ++
      "<p>Map the rejection to a catalog message in the view. <code>Fields.feedback</code> renders the translation below the password. The server keeps the submitted email and never echoes the password.</p>\n" ++
      "<pre><code data-language=\"bend\">def password_message(error: Form.Reason&lt;Gen.CredentialsPasswordError, Login.PasswordError&gt;) -&gt; GenMessages.Message:\n" ++
      "  match error:\n" ++
      "    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}\n" ++
      "    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}\n" ++
      "    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}\n" ++
      "    case Form.Broken{Form.Constraint{Gen.CredentialsPasswordTooShort{_}}}: GenMessages.RequiredField{}\n" ++
      "    case Form.Denied{Login.InvalidCredentials{}}: GenMessages.InvalidCredentials{}</code></pre>\n" ++
      "<p><code>Contract.SignIn</code> replaces the anonymous session row in <code>bwf_sessions</code> with a fresh token bound to <code>user</code>, rotates the CSRF token, sets the <code>Set-Cookie</code> header, and redirects the browser to the typed GET target.</p>"}},
    Book.Section{"signout", "Signing Out", Html.Trusted{
      "<p>Declare logout as a <code>POST</code> operation (never <code>GET</code>, so links or prefetches cannot log users out) with <code>Controller.Context</code> or <code>Controller.SignedIn</code>, and return <code>Contract.SignOut</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">Gen.Logout303{Contract.SignOut{context, url(\"/\")}}</code></pre>\n" ++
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
      "<p>Journal appelle <code>Auth.hash_password</code> uniquement dans l’action finale d’inscription. <code>Gen.encode_NewPassword</code> extrait la chaîne vérifiée. <code>store_account</code> traite le résultat avant l’insertion.</p>\n" ++
      "<pre><code data-language=\"bend\">def action(context: Controller.Context, account: Gen.Registration) -&gt; IO(Gen.RegisterResult(Account.BusinessError)):\n" ++
      "  Gen.Registration{name, email, password} = account\n" ++
      "  do IO&lt;Gen.RegisterResult(Account.BusinessError)&gt;:\n" ++
      "    hash : Result&lt;&amp;1, &amp;1, U32 &amp; String, Auth.PasswordHash&gt; &lt;- Auth.hash_password(Auth.Password{Gen.encode_NewPassword(password)})\n" ++
      "    store_account(hash, context, name, email)</code></pre>\n" ++
      "<p>Seule la soumission finale recherche le compte et vérifie le mot de passe. Une prévalidation vérifie les contraintes OpenAPI sans ouvrir de session.</p>\n" ++
      "<pre><code data-language=\"typedsql\">def action(context: Controller.Context, input: Gen.Credentials) -&gt; IO(Gen.LoginResult(Login.BusinessError)):\n" ++
      "  Gen.Credentials{address, password} = input\n" ++
      "  email = {Gen.UserEmail{Validation.normalize_email(Gen.encode_Email(address)), Unit{}} : Gen.UserEmail}\n" ++
      "  do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "    row &lt;- sql \"\"\"\n" ++
      "      SELECT id, password_hash FROM users WHERE email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    verify(context, Auth.Password{Gen.encode_CredentialsPassword(password)}, row)</code></pre>\n" ++
      "<pre><code data-language=\"bend\">def verify(context: Controller.Context, password: Auth.Password,\n" ++
      "           row: Sql.Outcome(Maybe&lt;&amp;2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)&gt;)) -&gt; IO(Gen.LoginResult(Login.BusinessError)):\n" ++
      "  match row:\n" ++
      "    case Fail{_}:\n" ++
      "      do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "        return Done{Gen.Login500{}}\n" ++
      "    case Done{None{}}:\n" ++
      "      do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "        return invalid_credentials()\n" ++
      "    case Done{Some{(id, Gen.UserPasswordHash{hash, _})}}:\n" ++
      "      do IO&lt;Gen.LoginResult(Login.BusinessError)&gt;:\n" ++
      "        ok : Bool &lt;- Auth.verify_stored(password, Auth.decode_hash(hash))\n" ++
      "        return authenticated(ok, context, id)</code></pre>\n" ++
      "<p>Une adresse inconnue et un mot de passe incorrect produisent la même erreur <code>invalid_credentials</code> sur le champ <code>password</code> en HTTP 422. Une erreur SQL produit une réponse 500.</p>"}},
    Book.Section{"signin", "Connexion et rotation de session", Html.Trusted{
      "<p>Utilisez <code>Controller.Context</code> dans les actions de connexion et d’inscription afin que le formulaire dispose d’un jeton CSRF avant l’authentification. Une fois les identifiants vérifiés, renvoyez <code>Contract.SignIn</code> dans une redirection <code>303</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def invalid_credentials() -&gt; Gen.LoginResult(Login.BusinessError):\n" ++
      "  Fail{Form.Business{Gen.CredentialsFieldPassword{}, Login.InvalidCredentials{}}}\n" ++
      "\n" ++
      "def authenticated(ok: Bool, context: Controller.Context, user: Gen.UserId) -&gt; Gen.LoginResult(Login.BusinessError):\n" ++
      "  match ok:\n" ++
      "    case False{}: invalid_credentials()\n" ++
      "    case True{}: Done{Gen.Login303{Contract.SignIn{context, user, url(\"/\")}}}</code></pre>\n" ++
      "<p>Dans la vue, associez le refus au message du catalogue. Le composant <code>Fields.feedback</code> affiche la traduction sous le mot de passe. Le serveur conserve l’adresse saisie et ne renvoie jamais le mot de passe.</p>\n" ++
      "<pre><code data-language=\"bend\">def password_message(error: Form.Reason&lt;Gen.CredentialsPasswordError, Login.PasswordError&gt;) -&gt; GenMessages.Message:\n" ++
      "  match error:\n" ++
      "    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}\n" ++
      "    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}\n" ++
      "    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}\n" ++
      "    case Form.Broken{Form.Constraint{Gen.CredentialsPasswordTooShort{_}}}: GenMessages.RequiredField{}\n" ++
      "    case Form.Denied{Login.InvalidCredentials{}}: GenMessages.InvalidCredentials{}</code></pre>\n" ++
      "<p><code>Contract.SignIn</code> remplace la ligne de session anonyme dans <code>bwf_sessions</code> par un nouveau jeton lié à <code>user</code>, fait tourner le jeton CSRF, envoie l’en-tête <code>Set-Cookie</code> et redirige vers la destination GET typée.</p>"}},
    Book.Section{"signout", "Déconnexion", Html.Trusted{
      "<p>Déclarez la déconnexion en <code>POST</code> (jamais en <code>GET</code>, pour éviter qu’un lien ou un préchargement déconnecte l’utilisateur) avec <code>Controller.Context</code> ou <code>Controller.SignedIn</code>, puis renvoyez <code>Contract.SignOut</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">Gen.Logout303{Contract.SignOut{context, url(\"/\")}}</code></pre>\n" ++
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
      "<li><strong>Authentication (route boundary):</strong> declared with <code>security: [{Session: []}]</code> in <code>openapi.yaml</code>. The router verifies the session cookie and gives your action a typed <code>Controller.SignedIn</code> value.</li>\n" ++
      "<li><strong>Authorization (resource policy):</strong> enforced explicitly by your action using the authenticated actor ID from <code>Controller.SignedIn</code>. Hiding an “Edit” button in HTML is only a UI convenience — the write action itself always enforces ownership.</li>\n" ++
      "</ul>"}},
    Book.Section{"actor", "Reading the Authenticated Actor", Html.Trusted{
      "<p>Always derive the actor from <code>Controller.SignedIn</code>, never from a form field or URL capture supplied by the client:</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.SignedIn{_, author, _} = context</code></pre>\n" ++
      "<p>In Journal, <code>bwf_sessions.user_id</code> references <code>users.id</code>. Both <code>author</code> and <code>Controller.signed_in_user(context)</code> have type <code>Gen.UserId</code>. Pass the ID directly to TypedSQL.</p>"}},
    Book.Section{"sql-write", "Enforcing Ownership at the SQL Write Boundary", Html.Trusted{
      "<p>The same <code>DELETE</code> checks both the slug and the signed-in author. With no matching row, the action stops at 404. Adding <code>format: Accept.Representation</code> after the context tells BWF to check <code>Accept</code> before the write. If the client accepts neither HTML nor JSON, BWF returns 406 and keeps the article. A successful deletion redirects HTML clients to the feed and returns an empty 204 to JSON clients.</p>\n" ++
      "<pre><code data-language=\"typedsql\">def deleted(format: Accept.Representation) -&gt; Gen.DeleteArticleResponse:\n" ++
      "  match format:\n" ++
      "    case Accept.Html{}: Gen.DeleteArticle303{Contract.To{url(\"/\")}}\n" ++
      "    case Accept.Json{}: Gen.DeleteArticle204{}\n" ++
      "\n" ++
      "def action(context: Controller.SignedIn, format: Accept.Representation, slug: Gen.ArticleSlug) -&gt; Action.Task&lt;Gen.DeleteArticleResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  do Action.Task:\n" ++
      "    _ &lt;- sql \"\"\"\n" ++
      "      DELETE FROM articles\n" ++
      "      WHERE slug = ${slug} AND author_id = ${author}\n" ++
      "      RETURNING id\n" ++
      "    \"\"\"\n" ++
      "    return deleted(format)</code></pre>\n"}},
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
      "<li><strong>Authentification (frontière HTTP) :</strong> déclarée via <code>security: [{Session: []}]</code> dans <code>openapi.yaml</code>. Le routeur vérifie le cookie de session et fournit un <code>Controller.SignedIn</code> typé à votre action.</li>\n" ++
      "<li><strong>Autorisation (politique sur la ressource) :</strong> appliquée explicitement par votre action à partir de l’identifiant porté par <code>Controller.SignedIn</code>. Masquer un bouton « Modifier » dans une vue HTML n’est qu’une commodité d’interface : c’est toujours l’action d’écriture qui applique la règle.</li>\n" ++
      "</ul>"}},
    Book.Section{"actor", "Lire l’identité de l’acteur connecté", Html.Trusted{
      "<p>Tirez toujours l’identifiant de l’acteur depuis <code>Controller.SignedIn</code>, jamais depuis un champ de formulaire ou un segment d’URL fourni par le client :</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.SignedIn{_, author, _} = context</code></pre>\n" ++
      "<p>Dans Journal, <code>bwf_sessions.user_id</code> référence <code>users.id</code>. La variable <code>author</code> et le résultat de <code>Controller.signed_in_user(context)</code> ont le type <code>Gen.UserId</code>. Passez cet identifiant directement à TypedSQL.</p>"}},
    Book.Section{"sql-write", "Appliquer les droits directement dans l’écriture SQL", Html.Trusted{
      "<p>Le <code>DELETE</code> vérifie le slug et l’auteur connecté dans la même requête. Si aucune ligne ne correspond, l’action s’arrête avec une 404. Ajoute <code>format: Accept.Representation</code> après le contexte pour que BWF vérifie <code>Accept</code> avant la suppression. Si le client refuse le HTML et le JSON, BWF renvoie 406 et conserve l’article. En cas de succès, les clients HTML sont redirigés vers l’accueil et les clients JSON reçoivent une réponse 204 vide.</p>\n" ++
      "<pre><code data-language=\"typedsql\">def deleted(format: Accept.Representation) -&gt; Gen.DeleteArticleResponse:\n" ++
      "  match format:\n" ++
      "    case Accept.Html{}: Gen.DeleteArticle303{Contract.To{url(\"/\")}}\n" ++
      "    case Accept.Json{}: Gen.DeleteArticle204{}\n" ++
      "\n" ++
      "def action(context: Controller.SignedIn, format: Accept.Representation, slug: Gen.ArticleSlug) -&gt; Action.Task&lt;Gen.DeleteArticleResponse&gt;:\n" ++
      "  Controller.SignedIn{_, author, _} = context\n" ++
      "  do Action.Task:\n" ++
      "    _ &lt;- sql \"\"\"\n" ++
      "      DELETE FROM articles\n" ++
      "      WHERE slug = ${slug} AND author_id = ${author}\n" ++
      "      RETURNING id\n" ++
      "    \"\"\"\n" ++
      "    return deleted(format)</code></pre>\n"}},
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
      "    ArticleSlug:\n" ++
      "      type: string\n" ++
      "      minLength: 1\n" ++
      "      not: {type: string, enum: [., ..]}\n" ++
      "    PublishedArticle:\n" ++
      "      type: object\n" ++
      "      additionalProperties: false\n" ++
      "      required: [slug]\n" ++
      "      properties:\n" ++
      "        slug: {$ref: '#/components/schemas/ArticleSlug'}\n" ++
      "        subtitle: { type: [string, \"null\"] }</code></pre>\n" ++
      "<ul>\n" ++
      "<li><strong>Omission vs <code>null</code>:</strong> optional nullable fields preserve the distinction between an omitted key (<code>{}</code>), explicit <code>null</code> (<code>{\"subtitle\": null}</code>), and a string value.</li>\n" ++
      "<li><strong>Exact numbers &amp; enums:</strong> decimal codecs preserve representation without floating-point drift; enum encoders emit original public labels.</li>\n" ++
      "<li><strong>Response safety:</strong> each response constructor pairs a status code with its exact schema type (e.g. <code>Gen.CreateArticle201{Gen.PublishedArticle{slug}, Unit{}}</code>).</li>\n" ++
      "</ul>"}},
    Book.Section{"negotiation", "Content Negotiation (HTML + JSON on One Route)", Html.Trusted{
      "<p>An operation can declare both <code>text/html</code> and <code>application/json</code> responses on the same URL. BWF inspects the <code>Accept</code> header before calling your action, sets <code>Vary: Accept</code>, and passes <code>format: Accept.Representation</code>:</p>\n" ++
      "<pre><code data-language=\"bend\">def created(format: Accept.Representation, article: Gen.PublishedArticle) -&gt; Gen.CreateArticleResponse&lt;format&gt;:\n" ++
      "  match format:\n" ++
      "    case Accept.Json{}: Gen.CreateArticle201{article, Unit{}}\n" ++
      "    case Accept.Html{}:\n" ++
      "      Gen.PublishedArticle{slug} = article\n" ++
      "      Gen.CreateArticle303{Contract.To{url(\"/article/{slug}\")}, Unit{}}</code></pre>\n" ++
      "<p>Browsers receive HTML pages and 303 redirects; API clients sending <code>Accept: application/json</code> receive typed JSON.</p>"}},
    Book.Section{"swagger", "Publishing the OpenAPI Document & Swagger UI", Html.Trusted{
      "<p>Your compiled contract is available at runtime as <code>Gen.document_json()</code>, so published docs can never drift from the running binary. BWF also ships <code>SwaggerUi</code> to render interactive documentation directly from that contract.</p>"}},
    Book.Section{"mcp", "Exposing Operations as MCP Tools (x-bwf-mcp)", Html.Trusted{
      "<p>Add <code>x-bwf-mcp: true</code> to any OpenAPI operation that declares a JSON success response:</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  securitySchemes:\n" ++
      "    Session: {type: apiKey, in: cookie, name: bwf_session}\n" ++
      "paths:\n" ++
      "  /articles:\n" ++
      "    post:\n" ++
      "      operationId: createArticle\n" ++
      "      summary: Publish a new article\n" ++
      "      security: [{Session: []}]\n" ++
      "      x-bwf-mcp: true</code></pre>\n" ++
      "<p>With <code>x-bwf-mcp: true</code> on at least one operation, the generated router mounts <code>/mcp</code> before the HTTP routes. In <code>main.bend</code>, import <code>./Gen/Routes.bend as GenRoutes</code> and call the same entry point for both.</p>\n" ++
      "<pre><code data-language=\"bend\">GenRoutes.dispatch(config, request)</code></pre>\n" ++
      "<p>(If you assemble an OpenAPI router manually without <code>import Gen/Routes.bend</code>, prepend <code>Gen.mount_mcp(~handler) &lt;&gt; Gen.mount(~handler)</code>.)</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Endpoint &amp; protocol:</strong> Streamable HTTP at <code>/mcp</code> (revision <code>2025-06-18</code>).</li>\n" ++
      "<li><strong>Tool mapping:</strong> tool name = <code>operationId</code>; description = <code>summary</code> (falling back to <code>description</code>). Path, query, and header parameters sit at top level in tool arguments; request body lives under <code>arguments.body</code>.</li>\n" ++
      "<li><strong>Security:</strong> MCP calls enforce the exact same <code>security</code>, <code>Cookie</code> session, and <code>X-CSRF-Token</code> checks as HTTP requests, and reject requests carrying a browser <code>Origin</code> header.</li>\n" ++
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
      "    ArticleSlug:\n" ++
      "      type: string\n" ++
      "      minLength: 1\n" ++
      "      not: {type: string, enum: [., ..]}\n" ++
      "    PublishedArticle:\n" ++
      "      type: object\n" ++
      "      additionalProperties: false\n" ++
      "      required: [slug]\n" ++
      "      properties:\n" ++
      "        slug: {$ref: '#/components/schemas/ArticleSlug'}\n" ++
      "        subtitle: { type: [string, \"null\"] }</code></pre>\n" ++
      "<ul>\n" ++
      "<li><strong>Omission vs <code>null</code> :</strong> un champ facultatif nullable distingue la clé absente (<code>{}</code>), le <code>null</code> explicite (<code>{\"subtitle\": null}</code>) et une valeur présente.</li>\n" ++
      "<li><strong>Nombres exacts et enums :</strong> les décimaux conservent leur représentation exacte sans flottants ; les enums émettent leurs libellés publics d’origine.</li>\n" ++
      "<li><strong>Sûreté des réponses :</strong> chaque constructeur de réponse lie le code HTTP au type exact du corps (ex. <code>Gen.CreateArticle201{Gen.PublishedArticle{slug}, Unit{}}</code>).</li>\n" ++
      "</ul>"}},
    Book.Section{"negotiation", "Négociation de contenu (HTML + JSON sur une route)", Html.Trusted{
      "<p>Une même opération peut déclarer <code>text/html</code> et <code>application/json</code>. BWF lit l’en-tête <code>Accept</code> avant d’appeler l’action, ajoute <code>Vary: Accept</code> et transmet <code>format: Accept.Representation</code> :</p>\n" ++
      "<pre><code data-language=\"bend\">def created(format: Accept.Representation, article: Gen.PublishedArticle) -&gt; Gen.CreateArticleResponse&lt;format&gt;:\n" ++
      "  match format:\n" ++
      "    case Accept.Json{}: Gen.CreateArticle201{article, Unit{}}\n" ++
      "    case Accept.Html{}:\n" ++
      "      Gen.PublishedArticle{slug} = article\n" ++
      "      Gen.CreateArticle303{Contract.To{url(\"/article/{slug}\")}, Unit{}}</code></pre>\n" ++
      "<p>Les navigateurs reçoivent des pages HTML et redirections 303 ; les clients API envoyant <code>Accept: application/json</code> reçoivent le JSON typé.</p>"}},
    Book.Section{"swagger", "Publier le contrat OpenAPI et Swagger UI", Html.Trusted{
      "<p>Le contrat compilé reste accessible à l’exécution via <code>Gen.document_json()</code>, garantissant que la documentation publiée ne diverge jamais du binaire. BWF inclut aussi <code>SwaggerUi</code> pour afficher la documentation interactive directement depuis ce contrat.</p>"}},
    Book.Section{"mcp", "Exposer des opérations en outils MCP (x-bwf-mcp)", Html.Trusted{
      "<p>Ajoutez <code>x-bwf-mcp: true</code> à toute opération OpenAPI déclarant un succès JSON :</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  securitySchemes:\n" ++
      "    Session: {type: apiKey, in: cookie, name: bwf_session}\n" ++
      "paths:\n" ++
      "  /articles:\n" ++
      "    post:\n" ++
      "      operationId: createArticle\n" ++
      "      summary: Publier un nouvel article\n" ++
      "      security: [{Session: []}]\n" ++
      "      x-bwf-mcp: true</code></pre>\n" ++
      "<p>Si au moins une opération porte <code>x-bwf-mcp: true</code>, le routeur généré monte <code>/mcp</code> avant les routes HTTP. Dans <code>main.bend</code>, importez <code>./Gen/Routes.bend as GenRoutes</code> et utilisez le même point d’entrée pour les deux.</p>\n" ++
      "<pre><code data-language=\"bend\">GenRoutes.dispatch(config, request)</code></pre>\n" ++
      "<p>(Si vous assemblez un routeur OpenAPI manuellement sans <code>import Gen/Routes.bend</code>, utilisez <code>Gen.mount_mcp(~handler) &lt;&gt; Gen.mount(~handler)</code>.)</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Point d’entrée et protocole :</strong> Streamable HTTP sur <code>/mcp</code> (révision <code>2025-06-18</code>).</li>\n" ++
      "<li><strong>Correspondance :</strong> nom d’outil = <code>operationId</code> ; description = <code>summary</code> (ou <code>description</code>). Les paramètres de chemin, query et en-tête sont au premier niveau ; le corps de requête est sous <code>arguments.body</code>.</li>\n" ++
      "<li><strong>Sécurité :</strong> MCP applique exactement les mêmes contrôles <code>security</code>, <code>Cookie</code> et <code>X-CSRF-Token</code> que HTTP, et refuse toute requête portant un en-tête <code>Origin</code>.</li>\n" ++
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
      "<p>On a public route, BWF reads the context type of <code>action</code>. Use <code>Controller.Config</code> for a health check and <code>Controller.Context</code> for a login page with CSRF protection.</p>"}},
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
    Book.Section{"access-levels", "Choosing the Action Context", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Context</th><th scope=\"col\">Creates session?</th><th scope=\"col\">Reads cookie?</th><th scope=\"col\">Best for</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Controller.Config</code></td><td>No</td><td>No</td><td>Health checks, OpenAPI/Swagger, purely public APIs</td></tr>\n" ++
      "<tr><td><code>Contract.Visitor</code></td><td>No cookie, no session</td><td>Yes (optional)</td><td>Public feeds &amp; articles personalized if signed in</td></tr>\n" ++
      "<tr><td><code>Controller.Context</code></td><td>Yes (if absent)</td><td>Yes</td><td>Login &amp; registration pages needing CSRF protection</td></tr>\n" ++
      "<tr><td><code>Controller.SignedIn</code></td><td>Redirects to login</td><td>Yes (required)</td><td>Protected pages, settings, and write endpoints</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"config", "Cookie Security & Configuration", Html.Trusted{
      "<p>Configure session cookie behavior in <code>Controller.Config</code> at startup:</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.Config{\n" ++
      "  database,       # PostgreSQL connection string\n" ++
      "  \"/login\",       # login_path for signed-in redirects\n" ++
      "  True{}          # secure_cookies: True{} behind HTTPS, False{} on local HTTP\n" ++
      "}</code></pre>\n" ++
      "<p>When an htmx request hits a protected route without a valid session, BWF responds with <code>HX-Location</code> to <code>login_path</code> so the browser opens the login page in the page body via HTMX.</p>"}}
  ]}

def sessions_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"sessions", Unit{}}, "Sessions",
    "Fonctionnement des sessions serveur PostgreSQL, options de cookies, liaison CSRF et choix du contexte de l’action.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF stocke les sessions côté serveur dans PostgreSQL (<code>bwf_sessions</code>) et n’envoie au navigateur qu’un jeton opaque dans un cookie <code>HttpOnly</code>. La déconnexion et la révocation prennent donc effet immédiatement côté serveur, sans attendre l’expiration d’un cookie ou d’un JWT.</p>\n" ++
      "<p>Sur une route publique, BWF lit le type du contexte de <code>action</code>. Utilisez <code>Controller.Config</code> pour une sonde de santé et <code>Controller.Context</code> pour une page de connexion protégée par CSRF.</p>"}},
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
    Book.Section{"access-levels", "Choisir le contexte de l’action", Html.Trusted{
      "<table><thead><tr><th scope=\"col\">Contexte</th><th scope=\"col\">Crée une session ?</th><th scope=\"col\">Lit le cookie ?</th><th scope=\"col\">Cas d’usage</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Controller.Config</code></td><td>Non</td><td>Non</td><td>Sondes de santé, Swagger/OpenAPI, API purement publiques</td></tr>\n" ++
      "<tr><td><code>Contract.Visitor</code></td><td>Sans cookie, aucune session</td><td>Oui (optionnel)</td><td>Flux et articles publics personnalisés si connecté</td></tr>\n" ++
      "<tr><td><code>Controller.Context</code></td><td>Oui (si absente)</td><td>Oui</td><td>Pages de connexion et d’inscription nécessitant CSRF</td></tr>\n" ++
      "<tr><td><code>Controller.SignedIn</code></td><td>Redirige vers login</td><td>Oui (obligatoire)</td><td>Pages protégées, paramètres et actions d’écriture</td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"config", "Sécurité des cookies et configuration", Html.Trusted{
      "<p>Configurez les cookies de session dans <code>Controller.Config</code> au démarrage :</p>\n" ++
      "<pre><code data-language=\"bend\">Controller.Config{\n" ++
      "  database,       # Chaîne de connexion PostgreSQL\n" ++
      "  \"/login\",       # login_path pour les redirections signed-in\n" ++
      "  True{}          # secure_cookies : True{} derrière HTTPS, False{} en HTTP local\n" ++
      "}</code></pre>\n" ++
      "<p>Si une requête htmx appelle une route protégée sans session valide, BWF renvoie <code>HX-Location</code> vers <code>login_path</code> afin d’ouvrir la page de connexion dans le corps de la page via HTMX.</p>"}}
  ]}
