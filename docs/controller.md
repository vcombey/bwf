# Du contrat OpenAPI au contrôleur du Journal

Pour suivre une requête, ouvre le contrat et cherche son `operationId`. Par exemple, la soumission de l’éditeur correspond à `POST /editor/{slug}` et à l’opération `updateArticle`. Le contrat déclare le type du slug, le formulaire reçu, les réponses possibles et la politique de session. [Contrat du Journal](../examples/canonical/openapi.yaml)

## Relier une opération à son action

Importe `./Gen/Routes.bend as GenRoutes` dans le point d’entrée pour monter les routes. À la compilation, Bwf génère le câblage interne à partir de `openapi.yaml` et associe chaque chemin + verbe HTTP à la fonction `action` d’un fichier `.bend` sous `routes/` (un verbe par fichier, avec `_param` pour les segments dynamiques) :

```text
GET  /                 → routes/get.bend
POST /articles         → routes/articles/post.bend
POST /editor/{slug}    → routes/editor/_slug/post.bend
```

Dans [le contrôleur de modification](../examples/canonical/routes/editor/_slug/post.bend), l’import relatif `../../../Gen/Types.bend` donne accès aux types générés. Le routeur passe les champs à `validate`, puis transmet à `action` le formulaire complet si toutes les vérifications réussissent.

```bend
def validate(context: Controller.SignedIn, slug: Gen.ArticleSlug, input: Gen.UpdateArticleInput) -> IO(Gen.UpdateArticleValidation(Draft.BusinessError)):
  Gen.fields_UpdateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,
    Form.keep(~Maybe<&2, Gen.ArticleFormTags>, ~Empty))

def action(context: Controller.SignedIn, address: Gen.ArticleSlug, input: Gen.ArticleForm) -> Action.Task<Gen.UpdateArticleResponse>:
  Controller.SignedIn{_, author, _} = context
  Gen.ArticleForm{title, description, body, tags} = input
  +slug = address
  do Action.Task:
    _ <- sql """
      UPDATE articles
      SET
        title = ${title},
        description = ${description},
        body = ${body},
        tags = journal_tags (COALESCE(${tags}, '')),
        updated_at = now()
      WHERE
        slug = ${slug}
        AND author_id = ${author}
      RETURNING
        slug
    """
    return redirect(url("/article/{slug}"))
```

Dans Journal, la clé étrangère UUID de `bwf_sessions.user_id` référence `users.id`. BWF en déduit le type `Gen.UserId` pour `author`, équivalent à `Sql.Id<"users">`. La clause `author_id = ${author}` limite la modification aux articles de cet utilisateur.

`bwf sync` génère les squelettes typés manquants sous `routes/` à partir d’`openapi.yaml` sans jamais écraser les fichiers existants. `bwf check` signale un fichier manquant, un fichier verbe orphelin sous `routes/` ou une signature incompatible avec le contrat. Les vues et les contrôleurs importent le même contrat pour utiliser les URL et les types générés, et tout fichier `.bend` peut contenir directement du HTML en ligne. [Contrat du Journal](../examples/canonical/openapi.yaml) · [Action de mise à jour](../examples/canonical/routes/editor/_slug/post.bend)

## Déclarer une limite de saisie

Dans le Journal, `ArticleForm.properties.title.maxLength` fixe la limite à 200 points de code Unicode. Le compilateur HTML de Bwf applique cette règle aux contrôles de l’éditeur de création et de modification, y compris ceux rendus par un composant. Pour un champ texte, le HTML rendu contient un `pattern` qui compte les points de code et un `maxlength` de 400 unités UTF-16. Ainsi, 200 emojis restent valides. Le décodeur Bend applique la même limite aux requêtes HTTP directes. Le rejet d’un titre composé d’espaces appartient au modèle.

Dans Journal, BWF reconnaît la validation de l’éditeur grâce à sa vue typée et aux réponses HTML 200 et 422 du POST. Avec `BWF-Validate: title`, le serveur vérifie le titre et renvoie le formulaire avec le statut 200 sans lancer l’écriture. Sans cet en-tête, le serveur vérifie tous les champs. En cas de refus, il renvoie le formulaire avec le statut 422. La vue reçoit `Gen.UpdateArticleView<Draft.BusinessError>` et choisit le message pour chaque erreur. Le type `Form.Secret` exclut la valeur brute d’un mot de passe de la vue.

Le [GET de l’article](../examples/canonical/routes/article/_slug/get.bend) affiche les commentaires et un lien vers `/article/{slug}/comments`. HTMX charge le formulaire à cette adresse. Sans JavaScript, le lien ouvre sa page dédiée.

Le [GET du formulaire](../examples/canonical/routes/article/_slug/comments/get.bend) reçoit `slug` et `form: Gen.CommentView<Draft.CommentBusinessError>`. BWF rappelle ce GET pour une vérification ou un refus HTML. Le serveur vérifie la session sans relire l’article et les commentaires. En cas de refus, HTMX reçoit le formulaire en 422 et un envoi classique reçoit la page du formulaire en 422. Le [POST](../examples/canonical/routes/article/_slug/comments/post.bend) vérifie que l’article existe lors de l’insertion. Si l’article a disparu, un commentaire valide à publier reçoit une 404.

Une action GET peut recevoir plusieurs états de formulaire. Seul celui du POST concerné est renseigné. La [sélection de la page](form-validation.md#choix-de-la-vue-html) tient compte de l’URL locale de HTMX ou du référent du navigateur lorsque plusieurs GET acceptent le même type.

Les tableaux de scalaires utilisent plusieurs occurrences de la même clé. Une case booléenne cochée envoie `true` par défaut. Une case décochée omet la clé. Pour permettre un choix explicite entre vrai et faux sur un champ obligatoire, utilise deux radios ou un sélecteur. Les propriétés objet, les valeurs nulles et les fichiers demandent une autre représentation que celle acceptée par le décodeur URL-encodé.

## Ce que fait Bwf avant d’appeler l’action

1. Le routeur choisit le chemin le plus spécifique, puis la méthode HTTP. Une URL inconnue donne 404. Une méthode refusée donne 405 avec l’en-tête `Allow`. Dans Journal, `/editor` ouvre le formulaire de création et `/editor/{slug}` celui de modification.
2. Bwf décode les captures et la query. Un paramètre de query scalaire répété ou invalide donne 400. L’accueil reçoit directement `Gen.HomeQuery`, avec un numéro de page facultatif et un filtre de flux énuméré.
3. BWF vérifie la règle `security` de l’opération ou, à défaut, celle du document. La sonde `/healthz` et le document OpenAPI restent accessibles quand PostgreSQL est arrêté.
4. Pour un formulaire, Bwf vérifie le type de contenu, la session et le CSRF avant de transmettre les champs décodés. Un jeton invalide donne 403. Sur une action protégée, un visiteur avec un jeton valide est redirigé vers la connexion. Un formulaire incompatible avec son schéma donne 422. Les règles métier, par exemple vérifier que l’utilisateur possède l’article, restent dans l’action. [Session et CSRF](../src/Bwf/Controller.bend) · [Adaptation du contrat](../src/Bwf/Contract.bend)

## Déclarer l’authentification

Dans le contrat de Journal, le schéma `Session` désigne le cookie géré par BWF.

```yaml
components:
  securitySchemes:
    Session: {type: apiKey, in: cookie, name: bwf_session}
```

| Opération | Règle OpenAPI | Contexte de l’action |
| --- | --- | --- |
| `GET /editor` | `security: [{Session: []}]` | `Controller.SignedIn` exige une session liée à un utilisateur. |
| `GET /` | `security: [{Session: []}, {}]` | `Contract.Visitor` permet de personnaliser le flux si le lecteur est connecté. |
| `GET /healthz` | `security: []` | `Controller.Config` évite tout chargement de session. |
| `GET /login` | `security: []` | `Controller.Context` ouvre une session anonyme pour le jeton CSRF. |

Sans règle globale, tu peux omettre `security: []`. Sinon, cette liste vide annule l’exigence globale pour l’opération. Le compilateur lit le paramètre de contexte de `action` après la locale éventuelle et refuse un type incompatible. Pour les formulaires URL-encodés, `bwf sync` prévoit une session dès la création du contrôleur.

## Choisir le statut selon le format

Dans Journal, `GET /article/{slug}` déclare deux représentations du même statut 200. BWF transmet donc automatiquement le paramètre `format` à l’action.

Pour `POST /articles`, le contrat décrit un succès 201 en JSON et une redirection 303 avec `Location`. BWF en déduit le type `Gen.CreateArticleResponse<format>`. Le compilateur refuse une redirection dans la branche JSON ou une réponse 201 dans la branche HTML. Le statut 200 de prévalidation reste disponible dans les deux formats.

Pour `DELETE /article/{slug}`, les deux succès sont sans corps. Lorsque le contrat associe un 204 à une redirection 303 avec `Location`, BWF réserve par convention le 204 au JSON et le 303 au HTML. L’action reçoit `format: Accept.Representation` après le contexte et renvoie `Gen.DeleteArticleResponse<format>` dans `Action.Task`. BWF lit `Accept` avant la requête SQL et renvoie 406 si aucun des deux formats ne convient. Un 204 seul, comme pour les favoris, reste utilisable quel que soit le format.

## Exposer une opération en MCP

Créez `mcp.bend` à côté de `openapi.yaml`. Dans Journal, ce fichier sélectionne trois opérations.

```bend
import Base
import ./Gen/Types.bend as Gen

def tools() -> List<&2, Gen.McpTool>:
  [
    Gen.McpArticle{},
    Gen.McpSearchArticles{},
    Gen.McpCreateArticle{}
  ]
```

Le routeur généré monte `POST /mcp` uniquement si ce fichier existe. Seuls les outils renvoyés par `tools()` peuvent être listés ou appelés. Chaque constructeur correspond à une opération compatible dont le succès final peut être envoyé en JSON. Un aperçu de validation ne suffit pas. Si l’opération disparaît ou devient incompatible, `bwf check` signale le constructeur inconnu. HTTP et MCP partagent le contrôleur, la session et les contrôles CSRF.

Le nom de l’outil reprend l’`operationId`. Sa description reprend `summary`, puis `description` si le résumé est vide. Les paramètres de chemin, de query et d’en-tête sont au premier niveau des arguments. Le corps JSON ou les champs du formulaire se placent dans `body`. `bwf check` indique si deux arguments ont le même nom ou si l’opération utilise un format que Bwf ne sait pas exposer.

Le client fournit l’en-tête `Cookie` pour utiliser une session existante et `X-CSRF-Token` si l’opération vérifie le CSRF. Bwf applique les mêmes vérifications que pour une requête HTTP ordinaire. Utilise un client qui peut configurer ces en-têtes pour appeler une opération protégée. Le point d’entrée refuse les requêtes qui portent un en-tête `Origin`.

Le Journal expose `searchArticles`, `article` et `createArticle`. Pour rechercher des articles, envoie par exemple `{"tags":["bend","postgres"]}` à `QUERY /articles` ou passe cet objet dans `arguments.body` à l’outil `searchArticles`. Pour lire un article, passe son `slug` à `article`. Pour publier depuis une session connectée, appelle `createArticle` avec `arguments.body` contenant `title`, `description`, `body` et, éventuellement, `tags`. L’outil renvoie le `slug` du nouvel article. La réponse MCP contient le JSON en texte et, pour un objet, dans `structuredContent`. [Contrat du Journal](../examples/canonical/openapi.yaml) · [Point d’entrée du Journal](../examples/canonical/main.bend)

## Répondre et rediriger

`Gen.UpdateArticle303{Contract.To{url("/article/{slug}")}}` construit une redirection 303 vers la page de l’article. `url()` vérifie que le contrat expose une route GET pour ce chemin et que `slug` a le type attendu. Une route qui accepte uniquement POST ne peut pas servir de destination.

Dans [le projet de départ](../templates/application/main.bend), `GenRoutes.dispatch(config, request)` exécute l’action puis applique les layouts de la route aux pages HTML. Si une action, un layout ou une page d’erreur demande la locale, appelez `GenRoutes.dispatch(locale, config, request)`. Le [Journal](../examples/canonical/main.bend) appelle `GenRoutes.dispatch_localized(~Form.inline_error, config, request)`. Le routeur choisit la langue à partir de `Accept-Language` et ajoute `Vary: Accept-Language` aux réponses HTML. Pour imposer la langue, utilisez `GenRoutes.dispatch_with_form_theme(~Form.inline_error, locale, config, request)`.

Définissez le document commun dans [`routes/layout.bend`](../examples/canonical/routes/layout.bend). Le [layout d’inscription](../examples/canonical/routes/register/layout.bend) ajoute le titre et le lien de connexion au formulaire initial et à la page de validation 422. Les fragments de validation contiennent uniquement le formulaire. Un layout peut demander les paramètres typés du chemin jusqu’à son dossier et la session déjà vérifiée. Le générateur refuse un layout qui exige `Controller.SignedIn` au-dessus d’une route publique.

Les fragments, les redirections et les réponses JSON évitent les layouts. Bwf ajoute les champs CSRF aux formulaires locaux. Pour monter manuellement les routes, les fonctions de `Router` et `GenRoutes.endpoints` restent disponibles.

Pour personnaliser l’en-tête du document, placez un `<head>` à la racine de la vue, à côté du contenu. Un fragment `<>…</>` permet de retourner les deux ensemble.

```bend
<>
  <head>
    <title>{title}</title>
    <meta name="description" content={description} />
  </head>
  <article><h1>{title}</h1></article>
</>
```

Bwf ajoute les éléments du `<head>` de la vue après ceux du layout. Le dernier `<title>` de la vue remplace celui du layout. Si la vue omet le titre, le layout fournit le titre par défaut. Un fragment HTMX renvoie uniquement le contenu visible. [Route d’article](../examples/canonical/routes/article/_slug/get.bend)

### Rendre une page autonome

Donnez à la vue un unique élément racine `<html>` pour définir son propre document. Bwf rend alors ce document directement et ajoute le `<!doctype html>`. La règle examine l’arbre HTML de la vue, donc du texte échappé comme `"<html>"` dans un bloc de code suit le rendu habituel.

```bend
<html lang="fr">
  <head><title>État du service</title></head>
  <body><h1>État du service</h1></body>
</html>
```

Renvoyez cette vue dans le constructeur `text/html` du statut déclaré dans OpenAPI ou avec `Controller.render(view)`. BWF déduit le rendu des en-têtes HTMX pour les actions générées. [Vue Swagger](../src/Bwf/SwaggerUi.bend)

### Personnaliser les pages d’erreur

Le Journal définit une [404](../examples/canonical/routes/not_found.bend) avec `def not_found() -> Html.Html` et une [500](../examples/canonical/routes/error.bend) avec `def error() -> Html.Html`. La 404 conserve le menu et la 500 fournit un document autonome. Ces deux fonctions sont pures.

Pour une URL inconnue, Bwf cherche `not_found.bend` dans le dossier reconnu le plus proche puis remonte vers la racine. La vue hérite des layouts de son dossier. Si un layout échoue, la recherche de `error.bend` commence au dossier parent pour éviter de relancer le layout en échec. Bwf dispose de ses propres pages de secours. [ADR sur les layouts](adr/0019-layouts-et-pages-erreur-par-dossier.md)

Dans Journal, BWF reconnaît les réponses 404 et 500 communes à partir de leur contenu. Déclarez les trois formats sur une réponse exacte sans en-têtes personnalisés. Le générateur vérifie le contenu à la compilation. Le format de l’erreur dépend de `Accept` même si le succès est une redirection. Par exemple, une suppression sans ligne correspondante produit la page `not_found.bend` en HTML ou `{"statusCode":404,"message":"Not found"}` en JSON.

```yaml
'404':
  description: Not Found
  content: &ErrorContent
    text/html:
      schema: {type: string}
    application/json:
      schema:
        type: object
        required: [statusCode, message]
        properties:
          statusCode: {type: integer}
          message: {type: string}
    text/plain:
      schema: {type: string}
'500':
  description: Internal Server Error
  content: *ErrorContent
```

Sans cette extension, chaque réponse conserve les formats déclarés dans OpenAPI. Une action peut demander la page locale avec `Gen.Home404Page{}` si l’opération `home` déclare un statut 404 explicite, uniquement en `text/html`, sans en-têtes de réponse. `Gen.Home404{view}` permet de fournir un contenu spécifique. Si le même statut propose aussi JSON, utilisez `Gen.Home404Page{Unit{}}` pour le HTML et passez la valeur JSON typée pour JSON. Ajoutez les en-têtes déclarés en dernier argument.

Si `Accept` préfère JSON, Bwf renvoie un objet avec `statusCode` et `message`. Si le client refuse HTML et JSON, Bwf renvoie le message en `text/plain` quand ce format est accepté, puis un corps vide dans les autres cas. Toutes les variantes conservent le statut et portent `Vary: Accept`. Les réponses produites par une action suivent les formats d’OpenAPI. Vous pouvez réutiliser les mêmes vues HTML dans les constructeurs déclarés avec `text/html`. [ADR sur les réponses d’erreur](adr/0007-reponses-erreur-du-framework.md)

### Exécuter une requête SQL dans une action

Importez `Action.bend as Action` et déclarez la réponse une seule fois dans `Action.Task<…>`. Terminez la fonction par un bloc `do Action.Task:`. BWF développe cette syntaxe en `Action.run` et produit une fonction de type `IO(…)` pour le routeur. Les tâches explicites à deux paramètres restent disponibles pour les fonctions intermédiaires.

Dans ce bloc, `return redirect(url("/article/{slug}"))` construit la destination GET typée de la réponse 303. BWF vérifie le chemin et les paramètres dans OpenAPI. Une URL libre ne peut pas servir de destination.

```bend
def heading(value: Gen.ArticleTitle) -> Html.Html:
  Gen.ArticleTitle{title, _} = value
  <h1>{title}</h1>

def headline(slug: Gen.ArticleSlug) -> Action.Task<Gen.ArticleResponse<Accept.Html{}>>:
  do Action.Task:
    value <- sql """SELECT title FROM articles WHERE slug = ${slug} LIMIT 1"""
    return Gen.Article200{heading(value)}
```

Ici, une ligne donne le titre, une absence arrête l’action avec sa 404 et un échec SQL avec sa 500. Dans un layout, renvoyez directement `Action.Task<ErrorPage.Error, Html.Html>`. La même lecture y donne un `Maybe` et une panne SQL interrompt le rendu avec `ErrorPage.Internal{}`.

OpenAPI génère `attempt_<famille>` à partir d’une réponse `500` compatible. Il génère aussi `require_<famille>` si la réponse `404` est compatible ou absente du contrat. Ces fonctions prennent en charge les réponses exactes sans en-têtes déclarés, avec les trois formats d’erreur communs, un corps `text/plain`, `text/html` ou vide.

- `attempt` extrait la valeur d’une requête réussie. `None{}` et `[]` restent des valeurs valides. Un échec SQL produit la réponse `500` déclarée. Bwf journalise la catégorie de l’erreur sans le message brut du pilote.
- `require` extrait la ligne dont l’action a besoin. `None{}` produit la `404` déclarée ou, si le contrat ne déclare aucune `404`, la `500`. Une erreur SQL produit la `500`.

La [publication d’un article](../examples/canonical/routes/articles/post.bend) utilise `article <- sql as Gen.PublishedArticle` avec `INSERT … RETURNING slug`. Le contrat ne déclare aucune `404`. Si PostgreSQL ne renvoie aucune ligne ou si le slug est invalide, BWF interrompt donc l’action avec une `500`.

En dehors des liaisons directes dans une tâche ou une session SQL, l’expression `sql """…"""` décrit une opération de type `IO(Sql.Outcome(A))`. Vous pouvez la nommer avec `query = sql """…"""` ou la passer directement à `attempt`. Dans les deux cas, Bwf exécute la requête lorsque l’action atteint cette étape. Si une étape précédente interrompt l’action, la requête ne part pas. [Enregistrement d’un article](../examples/canonical/routes/editor/_slug/post.bend)

Pour un schéma d’erreur spécifique, importez `Action` et passez vos propres réponses typées à `Action.attempt` ou à `Action.require`. [Connexion avec une 401 personnalisée](../examples/canonical/routes/login/post.bend)

## Liens et formulaires dans une vue

```bend
<a href={url("/article/{slug}")}>Lire</a>
<form method="post" action={url("/article/{slug}/favorite")}>
  <button type="submit">Ajouter aux favoris</button>
</form>
```

Le nom entre accolades désigne une variable Bend. Dans la query, `?{page}&{order}` prend les variables du même nom. `?order={sort_order}` associe la clé publique `order` à une variable locale différente. Une valeur facultative `None{}` omet la clé. Pour un formulaire GET, le navigateur construit la query à partir des contrôles nommés. [Exemple complet avec deux paramètres](../examples/openapi/Article.bend)

## Servir une page et un fragment avec HTMX

Le layout de Journal charge le client local avec `{@Htmx.assets()}` et place `hx-boost="true"` sur la balise `<html>`. Les liens internes et les formulaires héritent de cet attribut. HTMX utilise leur `href` ou leur `action`. Pour choisir directement une opération, les attributs `hx-get`, `hx-post`, `hx-put`, `hx-patch` et `hx-delete` acceptent `url("…")`. Bwf vérifie le verbe et les paramètres contre le contrat importé. Les mêmes attributs existent avec le préfixe `data-hx-`. Un formulaire avec une destination typée conserve son `action` et sa `method`.

Pour une mutation `POST`, `PUT`, `PATCH` ou `DELETE` avec `Controller.Context` ou `Controller.SignedIn`, Bwf exige un jeton CSRF même si le contrat ne déclare aucun corps. Avec `Contract.Visitor`, une mutation sans corps reste accessible sans cookie. Si le client envoie le cookie de session, BWF vérifie la session et exige `X-CSRF-Token`. Le client HTMX de Bwf lit le jeton du document et ajoute `X-CSRF-Token` aux mutations de même origine.

Pour rejoindre une autre racine après une mutation, renvoyez une redirection `303`. Bwf la traduit en `HX-Location` et le navigateur charge le nouveau document avec ses scripts. Si un POST boosté renvoie directement du HTML, le navigateur conserve les scripts courants jusqu’à la prochaine navigation vers la nouvelle racine. Il ne rejoue jamais la mutation.

Une action renvoie le même constructeur HTML pour une visite directe et pour une requête HTMX. BWF applique le layout pour les visites directes, les restaurations d’historique et les navigations boostées sans cible. Pour une requête HTMX ciblée, BWF envoie le contenu de l’action sans layout. Le header `HX-Target` ne sélectionne aucun élément dans ce contenu.

Dans Journal, `href` et `hx-push-url` indiquent la page complète. `hx-get` demande [la liste seule](../examples/canonical/routes/feed/get.bend) à `/feed` ou [les articles du profil](../examples/canonical/routes/profile/_username/feed/get.bend) à `/profile/{username}/feed`. Ces routes ne chargent ni les tags populaires ni la biographie.

Dans le Journal, ajouter ou retirer un favori, suivre ou ne plus suivre un auteur, publier ou supprimer un commentaire renvoie toujours `204 No Content` en cas de succès. L’interface utilise `hx-push-url="false"` pour conserver l’adresse et `hx-swap="none"` pour laisser Auto Refresh actualiser la page. Ces interactions nécessitent JavaScript pour afficher les changements sans rechargement. Un POST classique réussi ne redirige pas le navigateur.

Si une requête HTMX reçoit une redirection de connexion, Bwf envoie `HX-Location` afin d’ouvrir la page de connexion dans la fenêtre entière. [Flux du Journal](../examples/canonical/components/Feed.bend) · [Route Favori](../examples/canonical/routes/article/_slug/favorite/post.bend)

Sur un formulaire HTMX, `data-bwf-clear-on-204="body"` demande à Bwf de vider le champ texte nommé `body` après une réponse 204. Bwf compare sa valeur actuelle aux données envoyées par HTMX, ce qui préserve les changements saisis pendant la requête. [Route d’article](../examples/canonical/routes/article/_slug/get.bend)

## Afficher une erreur dans un formulaire HTMX

`Alert` sépare le message (`Alert.Success{texte}` ou `Alert.Error{texte}`) de son rendu. `Alert.render` reçoit le message et les attributs de présentation de l’application. Le Journal applique le style `field-error` fourni par UI SDK.

Dans le layout, placez votre alerte de repli dans un `<template>` doté d’un `id`. Sur le formulaire HTMX, indiquez cet identifiant avec `data-bwf-form-error`. Après une réponse d’erreur générale ou une erreur réseau, Bwf affiche l’alerte dans le formulaire qui a envoyé la requête et conserve la saisie. Si la réponse fournit un message `text/plain`, Bwf l’affiche comme texte. À la prochaine tentative, Bwf retire l’alerte précédente. [Point d’entrée du Journal](../examples/canonical/main.bend) · [Route d’article](../examples/canonical/routes/article/_slug/get.bend)

### Associer une erreur à un champ OpenAPI

Sur `POST /register`, Journal accepte le même schéma en formulaire et en JSON. La [route POST](../examples/canonical/routes/register/post.bend) définit `action` et ajoute une validation métier.

```bend
def validate(context: Controller.Context, input: Gen.RegisterInput) -> IO(Gen.RegisterValidation(Account.BusinessError)):
  Gen.fields_Register(~Account.BusinessError,input,Account.username,Account.email,Form.keep(~Gen.NewPassword,~Empty))
```

BWF exécute `validate` à chaque demande de validation et à chaque soumission. Seule une soumission valide appelle `action` avec un `Gen.Registration`. La [vue GET](../examples/canonical/routes/register/get.bend) choisit explicitement le message pour chaque erreur. Les réponses JSON réutilisent ces choix. Pour HTML, la vue écrit le balisage à l’endroit voulu.

```bend
def username_feedback(locale: GenMessages.Locale, status: Form.Status<Gen.AccountUsernameError, Account.UsernameError>) -> Html.Html:
  match status:
    case Form.Unseen{}: <></>
    case Form.Passed{}: <span class="text-sm text-muted-foreground">{GenMessages.username_available(locale)}</span>
    case Form.Failed{reason}:
      <ui-field-error id="error-username" data-slot="field-error" data-bwf-error-for="username" match="true" role="alert">
        <strong>{GenMessages.translate(locale, username_message(reason))}</strong>
      </ui-field-error>
```

HTMX sélectionne la zone avec `hx-select`. Les champs ordinaires retrouvent leur valeur brute. Le mot de passe expose uniquement son état. [Contrat de validation et réponses 200 et 422](form-validation.md)
