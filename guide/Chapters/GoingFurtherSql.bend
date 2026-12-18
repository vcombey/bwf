import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import ../Book.bend as Book
import ../Guide.openapi.yaml as Api

def typed_sql_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"sql-type", Unit{}}, "Typed SQL",
    "Write arbitrary PostgreSQL queries directly inside Bend and let PostgreSQL verify parameter types, nullability, cardinality, and record projections at compile time.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>Query builders work for simple lookups, but break down as soon as you need CTEs, <code>EXISTS</code> subqueries, <code>LATERAL</code> joins, or custom PostgreSQL expressions. Conversely, raw SQL strings only fail at runtime.</p>\n" ++
      "<p>BWF solves this by asking PostgreSQL itself to <code>PREPARE</code> and describe every <code>sql \"\"\"...\"\"\"</code> block at build time against a temporary database built from your migrations. You get:</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Real PostgreSQL type inference:</strong> parameters, casts, expressions, and column nullability are checked by the same engine that runs them in production.</li>\n" ++
      "<li><strong>Zero manual row decoders:</strong> BWF generates parameter encoders and result decoders into scalars, tuples, or named records.</li>\n" ++
      "<li><strong>Compile-time error detection:</strong> misspelled columns, mismatched parameter types, or missing aliases fail during <code>bwf check</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"queries", "Basic Queries & Bound Parameters", Html.Trusted{
      "<p>Write a query inside <code>do IO&lt;...&gt;</code> with <code>sql \"\"\"...\"\"\"</code> and interpolate Bend variables using <code>${var}</code>:</p>\n" ++
      "<pre><code data-language=\"typedsql\">def find_credentials(email: Gen.Email) -&gt; IO(Sql.Outcome(Maybe&lt;&amp;2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)&gt;)):\n" ++
      "  do IO&lt;Sql.Outcome(Maybe&lt;&amp;2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)&gt;)&gt;:\n" ++
      "    user &lt;- sql \"\"\"\n" ++
      "      SELECT id, password_hash\n" ++
      "      FROM users\n" ++
      "      WHERE email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    return user</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Import <code>Gen/Types.bend</code> as <code>Gen</code>. TypedSQL binds the text of <code>Gen.Email</code> to <code>$1</code>. The validation proof stays in Bend. For <code>Maybe&lt;&amp;2, Gen.Email&gt;</code>, <code>None{}</code> binds SQL <code>NULL</code>.</li>\n" ++
      "<li>Inside controllers, <code>sql \"\"\"...\"\"\"</code> uses the application pool automatically. Outside controllers (scripts or standalone tests), pass an explicit database string with <code>sql(database) \"\"\"...\"\"\"</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"cardinality", "Cardinality & Nullability", Html.Trusted{
      "<p>In <code>do IO</code>, a query returns <code>Sql.Outcome(R)</code> (alias for <code>Result&lt;&amp;2, &amp;2, String, R&gt;</code>), where <code>Fail{err}</code> represents runtime database failures and <code>Done{value}</code> holds the typed result. BWF infers <code>R</code> from your SQL and schema:</p>\n" ++
      "<p>Binding <code>row &lt;- sql \"\"\"…\"\"\"</code> directly in <code>do Action.Task</code> handles SQL failures for you. An <a href=\"/chapitres/controleurs#task\">action</a> requires a row for a query that returns at most one. A <a href=\"/chapitres/vues-html#layout-sql\">layout</a> receives <code>Maybe</code> for the same query.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Query shape</th><th scope=\"col\">Example</th><th scope=\"col\">Inferred <code>R</code></th></tr></thead><tbody>\n" ++
      "<tr><td>Exactly 1 row</td><td><code>SELECT count(*) FROM articles</code></td><td><code>T</code></td></tr>\n" ++
      "<tr><td>At most 1 row</td><td><code>LIMIT 1</code>, primary key or <code>UNIQUE</code> lookup</td><td><code>Maybe&lt;&amp;2, T&gt;</code></td></tr>\n" ++
      "<tr><td>0 to N rows</td><td><code>SELECT ... FROM articles ORDER BY ...</code></td><td><code>List&lt;&amp;2, T&gt;</code></td></tr>\n" ++
      "</tbody></table>\n" ++
      "<ul>\n" ++
      "<li><strong>Single column</strong> → scalar type (<code>String</code>, <code>Bool</code>, <code>Gen.UserId</code>, …).</li>\n" ++
      "<li><strong>Multiple columns without projection</strong> → tuple (<code>Sql.BwfRowPair</code>).</li>\n" ++
      "<li><strong>Nullable column</strong> → wrapped in its own <code>Maybe&lt;&amp;2, ...&gt;</code>, separate from row absence (a matching row whose column is <code>NULL</code> decodes as <code>Some{None{}}</code>). Use <code>COALESCE(col, '')</code> when you want a non-nullable value.</li>\n" ++
      "</ul>"}},
    Book.Section{"projections", "Projecting Into Records (sql as)", Html.Trusted{
      "<p>Add <code>as TypeName</code> to decode columns directly into a Bend record:</p>\n" ++
      "<pre><code data-language=\"typedsql\">type AccountSettings is Data:\n" ++
      "  AccountSettings{username: Gen.Username, email: Gen.UserEmail, bio: String, image: String}\n" ++
      "\n" ++
      "def load_settings(user: Gen.UserId) -&gt; IO(Sql.Outcome(Maybe&lt;&amp;2, AccountSettings&gt;)):\n" ++
      "  do IO&lt;Sql.Outcome(Maybe&lt;&amp;2, AccountSettings&gt;)&gt;:\n" ++
      "    profile &lt;- sql as AccountSettings \"\"\"\n" ++
      "      SELECT username,\n" ++
      "             email,\n" ++
      "             COALESCE(bio, '')   AS bio,\n" ++
      "             COALESCE(image, '') AS image\n" ++
      "      FROM users\n" ++
      "      WHERE id = ${user}\n" ++
      "    \"\"\"\n" ++
      "    return profile</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Columns match record fields by <strong>alias name</strong>, regardless of column order in the <code>SELECT</code> list.</li>\n" ++
      "<li><code>sql as</code> also accepts generated OpenAPI models; for nested records, use quoted dotted aliases such as <code>u.username AS \"article.author.username\"</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"writes", "INSERT, UPDATE, DELETE & RETURNING", Html.Trusted{
      "<p>Write queries use the exact same syntax. Add <code>RETURNING</code> to retrieve generated IDs or slugs in the same round trip:</p>\n" ++
      "<pre><code data-language=\"typedsql\">slug &lt;- sql \"\"\"\n" ++
      "  INSERT INTO articles (slug, author_id, title, description, body, tags)\n" ++
      "  VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(COALESCE(${tags}, '')))\n" ++
      "  RETURNING slug\n" ++
      "\"\"\"</code></pre>"}},
    Book.Section{"types", "PostgreSQL → Bend Type Mapping", Html.Trusted{
      "<p>Every column has a type in <code>Gen/Types.bend</code>. In Journal, <code>SELECT title FROM articles</code> returns a <code>Gen.ArticleTitle</code> for each row. The foreign key <code>articles.author_id</code> shares <code>Gen.UserId</code> with <code>users.id</code>. The array <code>articles.tags</code> has type <code>List&lt;&amp;2, Maybe&lt;&amp;2, Gen.ArticleTags&gt;&gt;</code>.</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  schemas:\n" ++
      "    ArticleTitle:\n" ++
      "      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleTitle'\n" ++
      "    ArticleFormTitle:\n" ++
      "      $ref: '#/components/schemas/ArticleTitle'\n" ++
      "      minLength: 1\n" ++
      "      maxLength: 200</code></pre>\n" ++
      "<p>The form adds a length check to the shared title. In <code>SET title = ${title}</code>, TypedSQL accepts <code>Gen.ArticleTitle</code> and <code>Gen.ArticleFormTitle</code>. A raw <code>String</code> or a <code>Gen.ArticleBody</code> fails the build. For external text, handle the result of <code>Gen.make_ArticleTitle(text)</code>.</p>\n" ++
      "<p>Expressions without a column origin use the scalar types below. For example, <code>COALESCE(bio, '')</code> gives a <code>String</code>. A <code>bigint</code> parameter such as <code>to_timestamp(${from_unix}::bigint)</code> also accepts <code>U32</code> or <code>Maybe&lt;&amp;2, U32&gt;</code>.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">PostgreSQL</th><th scope=\"col\">Bend</th></tr></thead><tbody>\n" ++
      "<tr><td><code>text</code>, <code>varchar</code></td><td><code>String</code></td></tr>\n" ++
      "<tr><td><code>boolean</code></td><td><code>Bool</code></td></tr>\n" ++
      "<tr><td><code>smallint</code>, <code>integer</code>, <code>bigint</code></td><td><code>Sql.Integer</code></td></tr>\n" ++
      "<tr><td><code>numeric</code>, <code>decimal</code></td><td><code>Sql.Decimal</code></td></tr>\n" ++
      "<tr><td><code>uuid</code></td><td><code>Sql.Uuid</code></td></tr>\n" ++
      "<tr><td><code>timestamp</code>, <code>timestamptz</code></td><td><code>Sql.Timestamp</code></td></tr>\n" ++
      "<tr><td><code>bytea</code></td><td><code>Sql.Bytes</code></td></tr>\n" ++
      "<tr><td>PostgreSQL <code>ENUM</code> type <code>e</code></td><td><code>Sql.Enum&lt;\"e\"&gt;</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"troubleshooting", "Troubleshooting", Html.Trusted{
      "<h3>Missing alias on computed expressions with <code>sql as</code></h3>\n" ++
      "<p>Expressions like <code>COALESCE(bio, '')</code> or <code>EXISTS(...)</code> have generic SQL column names. Always add <code>AS field_name</code> matching the target Bend record field.</p>\n" ++
      "<h3><code>Sql.Id</code> table mismatch</h3>\n" ++
      "<p>Passing a <code>Sql.Id&lt;\"articles\"&gt;</code> into a column referencing <code>users(id)</code> fails typechecking. Ensure each ID carries the referenced table tag.</p>\n" ++
      "<h3><code>initdb</code> / <code>pg_ctl</code> not found during <code>bwf check</code></h3>\n" ++
      "<p>Export <code>BWF_PG_BIN=\"$(pg_config --bindir)\"</code> so BWF can start its temporary compile-time PostgreSQL instance.</p>"}}
  ]}

def typed_sql_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"sql-type", Unit{}}, "Typed SQL",
    "Écrire du SQL PostgreSQL directement dans Bend et laisser PostgreSQL vérifier les paramètres, la nullabilité, la cardinalité et les projections à la compilation.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Un query builder suffit pour des lectures simples, mais montre vite ses limites dès qu’il faut des CTE, des sous-requêtes <code>EXISTS</code>, des jointures <code>LATERAL</code> ou des expressions PostgreSQL. À l’inverse, du SQL en chaînes brutes n’échoue qu’à l’exécution.</p>\n" ++
      "<p>BWF résout ce dilemme en demandant à PostgreSQL lui-même de préparer (<code>PREPARE</code>) et décrire chaque bloc <code>sql \"\"\"...\"\"\"</code> à la compilation sur une base temporaire construite depuis vos migrations :</p>\n" ++
      "<ul>\n" ++
      "<li><strong>Inférence PostgreSQL réelle :</strong> paramètres, casts, expressions et nullabilité sont vérifiés par le moteur qui exécutera la requête en production.</li>\n" ++
      "<li><strong>Zéro décodeur manuel :</strong> BWF génère les encodeurs de paramètres et décodeurs vers scalaires, tuples ou records nommés.</li>\n" ++
      "<li><strong>Erreurs détectées au build :</strong> colonne mal orthographiée, type de paramètre incompatible ou alias manquant échouent dès <code>bwf check</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"queries", "Requêtes de base et paramètres liés", Html.Trusted{
      "<p>Dans un bloc <code>do IO&lt;...&gt;</code>, écrivez votre requête avec <code>sql \"\"\"...\"\"\"</code> et interpolez les variables Bend avec <code>${var}</code> :</p>\n" ++
      "<pre><code data-language=\"typedsql\">def find_credentials(email: Gen.Email) -&gt; IO(Sql.Outcome(Maybe&lt;&amp;2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)&gt;)):\n" ++
      "  do IO&lt;Sql.Outcome(Maybe&lt;&amp;2, Sql.BwfRowPair(Gen.UserId, Gen.UserPasswordHash)&gt;)&gt;:\n" ++
      "    user &lt;- sql \"\"\"\n" ++
      "      SELECT id, password_hash\n" ++
      "      FROM users\n" ++
      "      WHERE email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    return user</code></pre>\n" ++
      "<ul>\n" ++
      "<li>Importez <code>Gen/Types.bend</code> sous le nom <code>Gen</code>. TypedSQL lie le texte de <code>Gen.Email</code> au paramètre <code>$1</code>. La preuve de validation reste dans Bend. Avec <code>Maybe&lt;&amp;2, Gen.Email&gt;</code>, <code>None{}</code> donne <code>NULL</code> en SQL.</li>\n" ++
      "<li>Dans un contrôleur, <code>sql \"\"\"...\"\"\"</code> utilise automatiquement le pool de l’application. Hors contrôleur (scripts ou tests autonomes), passez la chaîne de connexion avec <code>sql(database) \"\"\"...\"\"\"</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"cardinality", "Cardinalité et nullabilité", Html.Trusted{
      "<p>Dans <code>do IO</code>, une requête renvoie <code>Sql.Outcome(R)</code> (alias de <code>Result&lt;&amp;2, &amp;2, String, R&gt;</code>), où <code>Fail{err}</code> couvre les erreurs d’exécution et <code>Done{val}</code> contient le résultat typé. BWF infère <code>R</code> depuis le SQL et le schéma :</p>\n" ++
      "<p>Une liaison directe <code>row &lt;- sql \"\"\"…\"\"\"</code> dans <code>do Action.Task</code> prend en charge les pannes SQL. Une <a href=\"/fr/chapitres/controleurs#task\">action</a> exige une ligne si la requête en renvoie au plus une. Un <a href=\"/fr/chapitres/vues-html#layout-sql\">layout</a> reçoit un <code>Maybe</code> pour cette même requête.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Forme de la requête</th><th scope=\"col\">Exemple</th><th scope=\"col\">Type <code>R</code> inféré</th></tr></thead><tbody>\n" ++
      "<tr><td>Exactement 1 ligne</td><td><code>SELECT count(*) FROM articles</code></td><td><code>T</code></td></tr>\n" ++
      "<tr><td>Au plus 1 ligne</td><td><code>LIMIT 1</code>, recherche par clé primaire ou colonne <code>UNIQUE</code></td><td><code>Maybe&lt;&amp;2, T&gt;</code></td></tr>\n" ++
      "<tr><td>0 à N lignes</td><td><code>SELECT ... FROM articles ORDER BY ...</code></td><td><code>List&lt;&amp;2, T&gt;</code></td></tr>\n" ++
      "</tbody></table>\n" ++
      "<ul>\n" ++
      "<li><strong>1 colonne</strong> → type scalaire direct (<code>String</code>, <code>Bool</code>, <code>Gen.UserId</code>…).</li>\n" ++
      "<li><strong>Plusieurs colonnes sans projection</strong> → tuple (<code>Sql.BwfRowPair</code>).</li>\n" ++
      "<li><strong>Colonne nullable</strong> → enveloppée dans son propre <code>Maybe&lt;&amp;2, ...&gt;</code>, distinct de l’absence de ligne (une ligne présente avec une colonne <code>NULL</code> donne <code>Some{None{}}</code>). Utilisez <code>COALESCE(col, '')</code> pour obtenir une valeur non nullable.</li>\n" ++
      "</ul>"}},
    Book.Section{"projections", "Projeter dans un record (sql as)", Html.Trusted{
      "<p>Ajoutez <code>as NomDuType</code> pour décoder les colonnes directement dans un record Bend :</p>\n" ++
      "<pre><code data-language=\"typedsql\">type AccountSettings is Data:\n" ++
      "  AccountSettings{username: Gen.Username, email: Gen.UserEmail, bio: String, image: String}\n" ++
      "\n" ++
      "def load_settings(user: Gen.UserId) -&gt; IO(Sql.Outcome(Maybe&lt;&amp;2, AccountSettings&gt;)):\n" ++
      "  do IO&lt;Sql.Outcome(Maybe&lt;&amp;2, AccountSettings&gt;)&gt;:\n" ++
      "    profile &lt;- sql as AccountSettings \"\"\"\n" ++
      "      SELECT username,\n" ++
      "             email,\n" ++
      "             COALESCE(bio, '')   AS bio,\n" ++
      "             COALESCE(image, '') AS image\n" ++
      "      FROM users\n" ++
      "      WHERE id = ${user}\n" ++
      "    \"\"\"\n" ++
      "    return profile</code></pre>\n" ++
      "<ul>\n" ++
      "<li>La correspondance se fait par <strong>nom d’alias</strong>, peu importe l’ordre des colonnes dans le <code>SELECT</code>.</li>\n" ++
      "<li><code>sql as</code> accepte aussi les modèles OpenAPI générés ; pour les records imbriqués, utilisez des alias pointés entre guillemets comme <code>u.username AS \"article.author.username\"</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"writes", "INSERT, UPDATE, DELETE et RETURNING", Html.Trusted{
      "<p>Les écritures suivent la même syntaxe. Ajoutez <code>RETURNING</code> pour récupérer un identifiant ou un slug généré dans le même aller-retour :</p>\n" ++
      "<pre><code data-language=\"typedsql\">slug &lt;- sql \"\"\"\n" ++
      "  INSERT INTO articles (slug, author_id, title, description, body, tags)\n" ++
      "  VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(COALESCE(${tags}, '')))\n" ++
      "  RETURNING slug\n" ++
      "\"\"\"</code></pre>"}},
    Book.Section{"types", "Correspondance PostgreSQL → Bend", Html.Trusted{
      "<p>Chaque colonne a un type dans <code>Gen/Types.bend</code>. Dans Journal, <code>SELECT title FROM articles</code> renvoie un <code>Gen.ArticleTitle</code> par ligne. La clé étrangère <code>articles.author_id</code> partage le type <code>Gen.UserId</code> de <code>users.id</code>. Le tableau <code>articles.tags</code> a le type <code>List&lt;&amp;2, Maybe&lt;&amp;2, Gen.ArticleTags&gt;&gt;</code>.</p>\n" ++
      "<pre><code data-language=\"yaml\">components:\n" ++
      "  schemas:\n" ++
      "    ArticleTitle:\n" ++
      "      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleTitle'\n" ++
      "    ArticleFormTitle:\n" ++
      "      $ref: '#/components/schemas/ArticleTitle'\n" ++
      "      minLength: 1\n" ++
      "      maxLength: 200</code></pre>\n" ++
      "<p>Le formulaire ajoute une contrainte de longueur au titre partagé. Dans <code>SET title = ${title}</code>, TypedSQL accepte <code>Gen.ArticleTitle</code> et <code>Gen.ArticleFormTitle</code>. Un <code>String</code> brut ou un <code>Gen.ArticleBody</code> provoque une erreur de compilation. Pour un texte externe, traitez le résultat de <code>Gen.make_ArticleTitle(text)</code>.</p>\n" ++
      "<p>Les expressions sans colonne d’origine utilisent les types scalaires ci-dessous. Par exemple, <code>COALESCE(bio, '')</code> donne un <code>String</code>. Un paramètre <code>bigint</code> comme <code>to_timestamp(${from_unix}::bigint)</code> accepte aussi <code>U32</code> ou <code>Maybe&lt;&amp;2, U32&gt;</code>.</p>\n" ++
      "<table><thead><tr><th scope=\"col\">PostgreSQL</th><th scope=\"col\">Bend</th></tr></thead><tbody>\n" ++
      "<tr><td><code>text</code>, <code>varchar</code></td><td><code>String</code></td></tr>\n" ++
      "<tr><td><code>boolean</code></td><td><code>Bool</code></td></tr>\n" ++
      "<tr><td><code>smallint</code>, <code>integer</code>, <code>bigint</code></td><td><code>Sql.Integer</code></td></tr>\n" ++
      "<tr><td><code>numeric</code>, <code>decimal</code></td><td><code>Sql.Decimal</code></td></tr>\n" ++
      "<tr><td><code>uuid</code></td><td><code>Sql.Uuid</code></td></tr>\n" ++
      "<tr><td><code>timestamp</code>, <code>timestamptz</code></td><td><code>Sql.Timestamp</code></td></tr>\n" ++
      "<tr><td><code>bytea</code></td><td><code>Sql.Bytes</code></td></tr>\n" ++
      "<tr><td>Type <code>ENUM</code> PostgreSQL <code>e</code></td><td><code>Sql.Enum&lt;\"e\"&gt;</code></td></tr>\n" ++
      "</tbody></table>"}},
    Book.Section{"troubleshooting", "Dépannage", Html.Trusted{
      "<h3>Alias manquant sur une expression calculée avec <code>sql as</code></h3>\n" ++
      "<p>Des expressions comme <code>COALESCE(bio, '')</code> ou <code>EXISTS(...)</code> n’ont pas de nom de colonne exploitable. Ajoutez toujours un <code>AS nom_du_champ</code> correspondant au record cible.</p>\n" ++
      "<h3>Type <code>Sql.Id</code> incompatible</h3>\n" ++
      "<p>Passer un <code>Sql.Id&lt;\"articles\"&gt;</code> à une colonne référençant <code>users(id)</code> échoue à la compilation. Vérifiez le tag de table de chaque identifiant.</p>\n" ++
      "<h3><code>initdb</code> / <code>pg_ctl</code> introuvable lors de <code>bwf check</code></h3>\n" ++
      "<p>Exportez <code>BWF_PG_BIN=\"$(pg_config --bindir)\"</code> afin que BWF puisse lancer son instance PostgreSQL temporaire de compilation.</p>"}}
  ]}

def relationships_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"relations-sql", Unit{}}, "Relationships",
    "Model one-to-many and many-to-many relationships in PostgreSQL, project joins safely into Bend, and compute per-viewer flags without N+1 queries.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>BWF has no lazy-loading ORM layer. Relationships live as real PostgreSQL foreign keys and join tables, and you load exactly the data a view needs in one explicit Typed SQL query.</p>\n" ++
      "<p>This eliminates N+1 queries by construction, lets PostgreSQL enforce referential integrity across every writer (HTTP actions, scripts, migrations), and surfaces <code>LEFT JOIN</code> nullability directly in your Bend types.</p>"}},
    Book.Section{"belongs-to", "One-to-Many & Foreign Keys", Html.Trusted{
      "<p>Express ownership or parent-child links with <code>REFERENCES</code> and a matching index:</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE article_comments (\n" ++
      "  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,\n" ++
      "  article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  author_id  uuid NOT NULL REFERENCES users(id)    ON DELETE CASCADE,\n" ++
      "  body text NOT NULL,\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");\n" ++
      "CREATE INDEX ON article_comments(article_id, id DESC);</code></pre>\n" ++
      "<h3>INNER JOIN vs LEFT JOIN nullability</h3>\n" ++
      "<ul>\n" ++
      "<li><code>INNER JOIN users u ON u.id = a.author_id</code>: because <code>u.username</code> is <code>NOT NULL</code>, Typed SQL projects it as <code>Gen.Username</code>.</li>\n" ++
      "<li><code>LEFT JOIN users u ON u.id = a.author_id</code>: right-side columns become nullable in SQL, so Typed SQL types <code>u.username</code> as <code>Maybe&lt;&amp;2, Gen.Username&gt;</code> unless coalesced.</li>\n" ++
      "</ul>"}},
    Book.Section{"many-to-many", "Many-to-Many Join Tables", Html.Trusted{
      "<p>Model favorites or follows with a composite primary key so PostgreSQL rejects duplicates atomically even under concurrent requests:</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE article_favorites (\n" ++
      "  user_id    uuid NOT NULL REFERENCES users(id)    ON DELETE CASCADE,\n" ++
      "  article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (user_id, article_id)\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE follows (\n" ++
      "  follower uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  followed uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (follower, followed)\n" ++
      ");</code></pre>"}},
    Book.Section{"viewer-state", "Per-Viewer Flags & Personalized Feeds", Html.Trusted{
      "<p>To render a shared list with viewer-specific state (favorite count + whether the current viewer favorited each item, or filtering by followed authors) without multiplying rows, combine scalar subqueries and <code>EXISTS</code> inside one Typed SQL projection:</p>\n" ++
      "<p>Use the raw string <code>tag</code> for the empty filter. The array comparison needs a typed element from <code>articles.tags</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}</code></pre>\n" ++
      "<pre><code data-language=\"typedsql\">rows &lt;- sql as Gen.ArticleSummary \"\"\"\n" ++
      "  SELECT a.slug, a.title, a.description, u.username,\n" ++
      "    COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS tags,\n" ++
      "    COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS \"favoritesCount\",\n" ++
      "    EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,\n" ++
      "    COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published\n" ++
      "  FROM articles a JOIN users u ON u.id = a.author_id\n" ++
      "  WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${filter_tag}::text])\n" ++
      "    AND (NOT ${following}::boolean OR EXISTS (\n" ++
      "      SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))\n" ++
      "  ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Here <code>viewer</code> has type <code>Maybe&lt;&amp;2, Gen.UserId&gt;</code>: when an anonymous visitor sends <code>None{}</code> (SQL <code>NULL</code>), both <code>EXISTS</code> expressions cleanly evaluate to <code>False{}</code>.</p>"}}
  ]}

def relationships_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"relations-sql", Unit{}}, "Relations",
    "Modéliser les relations 1-N et N-N dans PostgreSQL, projeter les jointures de façon typée dans Bend et calculer l’état par lecteur sans requêtes N+1.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>BWF n’utilise pas d’ORM à chargement paresseux. Les relations s’expriment par de vraies clés étrangères et tables de jointure PostgreSQL, et chaque vue charge exactement les colonnes nécessaires dans une requête Typed SQL explicite.</p>\n" ++
      "<p>Cela supprime les requêtes N+1 par construction, laisse PostgreSQL garantir l’intégrité référentielle pour tous les écrivains (actions HTTP, scripts, migrations) et reflète la nullabilité d’un <code>LEFT JOIN</code> directement dans les types Bend.</p>"}},
    Book.Section{"belongs-to", "Relations 1-N et clés étrangères", Html.Trusted{
      "<p>Déclarez les liens parent-enfant avec <code>REFERENCES</code> et un index adapté :</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE article_comments (\n" ++
      "  id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,\n" ++
      "  article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  author_id  uuid NOT NULL REFERENCES users(id)    ON DELETE CASCADE,\n" ++
      "  body text NOT NULL,\n" ++
      "  created_at timestamptz NOT NULL DEFAULT now()\n" ++
      ");\n" ++
      "CREATE INDEX ON article_comments(article_id, id DESC);</code></pre>\n" ++
      "<h3>Nullabilité : INNER JOIN vs LEFT JOIN</h3>\n" ++
      "<ul>\n" ++
      "<li><code>INNER JOIN users u ON u.id = a.author_id</code> : <code>u.username</code> étant <code>NOT NULL</code>, Typed SQL le projette en <code>Gen.Username</code>.</li>\n" ++
      "<li><code>LEFT JOIN users u ON u.id = a.author_id</code> : les colonnes de droite deviennent nullables en SQL, donc Typed SQL type <code>u.username</code> en <code>Maybe&lt;&amp;2, Gen.Username&gt;</code> sauf <code>COALESCE</code>.</li>\n" ++
      "</ul>"}},
    Book.Section{"many-to-many", "Tables de jointure N-N", Html.Trusted{
      "<p>Modélisez favoris ou abonnements avec une clé primaire composite afin que PostgreSQL empêche les doublons de façon atomique même sous concurrence :</p>\n" ++
      "<pre><code data-language=\"sql\">CREATE TABLE article_favorites (\n" ++
      "  user_id    uuid NOT NULL REFERENCES users(id)    ON DELETE CASCADE,\n" ++
      "  article_id uuid NOT NULL REFERENCES articles(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (user_id, article_id)\n" ++
      ");\n" ++
      "\n" ++
      "CREATE TABLE follows (\n" ++
      "  follower uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  followed uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,\n" ++
      "  PRIMARY KEY (follower, followed)\n" ++
      ");</code></pre>"}},
    Book.Section{"viewer-state", "État par lecteur et flux personnalisés", Html.Trusted{
      "<p>Pour afficher une liste partagée enrichie par l’état du lecteur courant (compteur global de favoris + indicateur « déjà en favori », ou filtre par auteurs suivis) sans dupliquer de lignes, combinez sous-requêtes scalaires et <code>EXISTS</code> dans une seule projection Typed SQL :</p>\n" ++
      "<p>Utilisez la chaîne <code>tag</code> pour tester si le filtre est vide. La comparaison de tableaux attend un élément du type de <code>articles.tags</code>.</p>\n" ++
      "<pre><code data-language=\"bend\">filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}</code></pre>\n" ++
      "<pre><code data-language=\"typedsql\">rows &lt;- sql as Gen.ArticleSummary \"\"\"\n" ++
      "  SELECT a.slug, a.title, a.description, u.username,\n" ++
      "    COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS tags,\n" ++
      "    COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS \"favoritesCount\",\n" ++
      "    EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,\n" ++
      "    COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published\n" ++
      "  FROM articles a JOIN users u ON u.id = a.author_id\n" ++
      "  WHERE (${tag}::text = '' OR a.tags @&gt; ARRAY[${filter_tag}::text])\n" ++
      "    AND (NOT ${following}::boolean OR EXISTS (\n" ++
      "      SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))\n" ++
      "  ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint\n" ++
      "\"\"\"</code></pre>\n" ++
      "<p>Ici <code>viewer</code> a le type <code>Maybe&lt;&amp;2, Gen.UserId&gt;</code> : pour un visiteur anonyme (<code>None{}</code> → <code>NULL</code> SQL), les deux expressions <code>EXISTS</code> s’évaluent proprement à <code>False{}</code>.</p>"}}
  ]}

def transactions_en() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"transactions-sql", Unit{}}, "Transactions",
    "Compose multi-statement PostgreSQL transactions with Sql.Session, recover from sub-failures with savepoints, and batch queries in pipelines.", [
    Book.Section{"introduction", "Introduction & Design", Html.Trusted{
      "<p>A standalone <code>sql \"\"\"...\"\"\"</code> block inside <code>do IO&lt;...&gt;</code> already runs inside its own PostgreSQL transaction. When multiple queries must succeed or roll back together — or when Bend code must inspect one query’s result before running the next — BWF models the unit of work as a composable <code>Sql.Session&lt;A&gt;</code> value.</p>\n" ++
      "<p>Because <code>Sql.Session&lt;A&gt;</code> is an explicit type rather than ambient thread-local state, helper functions declare in their signature that they run inside a transaction, and Auto Refresh only fires notifications when the outer transaction commits.</p>"}},
    Book.Section{"session", "Building & Running a Sql.Session", Html.Trusted{
      "<p>Inside <code>do Sql.Session&lt;A&gt;</code>, each <code>sql</code> binding yields its unwrapped typed value directly and short-circuits on failure:</p>\n" ++
      "<pre><code data-language=\"typedsql\">import ./Gen/Types.bend as Gen\n" ++
      "import bend-web-framework@0.1.2.0/Sql.bend as Sql\n" ++
      "\n" ++
      "def author_article_count(email: Gen.UserEmail) -&gt; Sql.Session&lt;Sql.Integer&gt;:\n" ++
      "  do Sql.Session&lt;Sql.Integer&gt;:\n" ++
      "    count &lt;- sql \"\"\"\n" ++
      "      SELECT COUNT(*) FROM articles\n" ++
      "      JOIN users ON users.id = articles.author_id\n" ++
      "      WHERE users.email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    return count</code></pre>\n" ++
      "<p>Execute the session on the application pool (or an explicit pool) at the transaction boundary:</p>\n" ++
      "<pre><code data-language=\"bend\"># Inside a BWF web app (uses the application pool):\n" ++
      "result : Sql.Outcome(Sql.Integer) &lt;- Sql.application_transaction(Sql.Integer, author_article_count(email))\n" ++
      "\n" ++
      "# With an explicit Sql.Pool:\n" ++
      "result : Sql.Outcome(Sql.Integer) &lt;- Sql.transaction(Sql.Integer, pool, author_article_count(email))</code></pre>\n" ++
      "<p>If any statement fails — or if your code calls <code>Sql.Session.fail(A, \"reason\")</code> — BWF rolls back the transaction and returns <code>Fail{reason}</code>.</p>"}},
    Book.Section{"savepoints", "Nested Transactions & Savepoints", Html.Trusted{
      "<p>To isolate a sub-operation that might fail without aborting the entire transaction, use PostgreSQL savepoints via <code>Sql.Session.attempt</code> or <code>Sql.Session.transaction</code>:</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Function</th><th scope=\"col\">Behavior on inner failure</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Sql.Session.attempt(A, step)</code></td><td>Rolls back to the savepoint and returns <code>Sql.Outcome(A)</code> so the outer session can recover and still commit</td></tr>\n" ++
      "<tr><td><code>Sql.Session.transaction(A, step)</code></td><td>Rolls back to the savepoint and propagates the failure outward</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<pre><code data-language=\"bend\">attempt_result : Sql.Outcome(Sql.Integer) &lt;- Sql.Session.attempt(Sql.Integer, risky_step)</code></pre>"}},
    Book.Section{"pipelines", "Pipelining Independent Queries", Html.Trusted{
      "<p>When a session runs multiple independent read statements, combine them with <code>Sql.pipeline_statement</code>, <code>Sql.pipeline_pair</code>, and <code>Sql.pipeline</code> to send them over PostgreSQL’s pipeline protocol in a single network round trip while preserving each query’s typed decoder.</p>"}}
  ]}

def transactions_fr() -> Book.Chapter:
  Book.Chapter{Api.ChapterSlugSegment{"transactions-sql", Unit{}}, "Transactions",
    "Composer des transactions PostgreSQL multi-requêtes avec Sql.Session, isoler des échecs avec les savepoints et regrouper les requêtes en pipeline.", [
    Book.Section{"introduction", "Introduction et philosophie", Html.Trusted{
      "<p>Un bloc <code>sql \"\"\"...\"\"\"</code> isolé dans <code>do IO&lt;...&gt;</code> s’exécute déjà dans sa propre transaction PostgreSQL. Dès que plusieurs requêtes doivent réussir ou échouer ensemble — ou que du code Bend doit décider entre deux requêtes — BWF modélise l’unité de travail par le type composable <code>Sql.Session&lt;A&gt;</code>.</p>\n" ++
      "<p>Comme <code>Sql.Session&lt;A&gt;</code> est explicite dans la signature, vos fonctions utilitaires indiquent clairement qu’elles participent à une transaction, et Auto Refresh ne déclenche les notifications qu’au commit de la transaction englobante.</p>"}},
    Book.Section{"session", "Écrire et exécuter une Sql.Session", Html.Trusted{
      "<p>Dans <code>do Sql.Session&lt;A&gt;</code>, chaque liaison <code>sql</code> renvoie directement la valeur typée et interrompt la session au premier échec :</p>\n" ++
      "<pre><code data-language=\"typedsql\">import ./Gen/Types.bend as Gen\n" ++
      "import bend-web-framework@0.1.2.0/Sql.bend as Sql\n" ++
      "\n" ++
      "def author_article_count(email: Gen.UserEmail) -&gt; Sql.Session&lt;Sql.Integer&gt;:\n" ++
      "  do Sql.Session&lt;Sql.Integer&gt;:\n" ++
      "    count &lt;- sql \"\"\"\n" ++
      "      SELECT COUNT(*) FROM articles\n" ++
      "      JOIN users ON users.id = articles.author_id\n" ++
      "      WHERE users.email = ${email}\n" ++
      "    \"\"\"\n" ++
      "    return count</code></pre>\n" ++
      "<p>Exécutez la session sur le pool de l’application (ou sur un pool explicite) à la frontière de la transaction :</p>\n" ++
      "<pre><code data-language=\"bend\"># Dans une app web BWF (pool applicatif) :\n" ++
      "result : Sql.Outcome(Sql.Integer) &lt;- Sql.application_transaction(Sql.Integer, author_article_count(email))\n" ++
      "\n" ++
      "# Sur un Sql.Pool explicite :\n" ++
      "result : Sql.Outcome(Sql.Integer) &lt;- Sql.transaction(Sql.Integer, pool, author_article_count(email))</code></pre>\n" ++
      "<p>Si une requête échoue — ou si votre code appelle <code>Sql.Session.fail(A, \"raison\")</code> — BWF effectue le rollback et renvoie <code>Fail{raison}</code>.</p>"}},
    Book.Section{"savepoints", "Transactions imbriquées et savepoints", Html.Trusted{
      "<p>Pour isoler une sous-opération susceptible d’échouer sans annuler toute la transaction, utilisez les savepoints PostgreSQL via <code>Sql.Session.attempt</code> ou <code>Sql.Session.transaction</code> :</p>\n" ++
      "<table><thead><tr><th scope=\"col\">Fonction</th><th scope=\"col\">Comportement en cas d’échec interne</th></tr></thead><tbody>\n" ++
      "<tr><td><code>Sql.Session.attempt(A, step)</code></td><td>Revient au savepoint et renvoie <code>Sql.Outcome(A)</code> pour permettre à la session englobante de récupérer et valider</td></tr>\n" ++
      "<tr><td><code>Sql.Session.transaction(A, step)</code></td><td>Revient au savepoint et propage l’échec vers l’extérieur</td></tr>\n" ++
      "</tbody></table>\n" ++
      "<pre><code data-language=\"bend\">attempt_result : Sql.Outcome(Sql.Integer) &lt;- Sql.Session.attempt(Sql.Integer, risky_step)</code></pre>"}},
    Book.Section{"pipelines", "Regrouper des requêtes indépendantes (Pipeline)", Html.Trusted{
      "<p>Quand une session exécute plusieurs lectures indépendantes, combinez-les avec <code>Sql.pipeline_statement</code>, <code>Sql.pipeline_pair</code> et <code>Sql.pipeline</code> afin de les envoyer en un seul aller-retour réseau PostgreSQL tout en conservant leurs décodeurs typés.</p>"}}
  ]}
