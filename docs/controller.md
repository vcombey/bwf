# Du contrat OpenAPI au contrôleur du Journal

Pour suivre une requête, ouvre le contrat et cherche son `operationId`. Par exemple, la soumission de l’éditeur correspond à `POST /editor/{slug}` et à l’opération `updateArticle`. Le contrat déclare le type du slug, le formulaire reçu, les réponses possibles et la politique de session. [Contrat du Journal](../examples/canonical/openapi.yaml)

## Où brancher l’action

Chaque opération du Journal a son propre fichier sous `Controller/`. Les sous-dossiers regroupent les actions d’une même fonctionnalité. Le module d’assemblage associe chaque opération à la fonction `action` de son contrôleur.

```bend
def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnCreateArticle{}: ArticleCreate.action
    case Api.OnUpdateArticle{}: ArticleUpdate.action
    case Api.OnDeleteArticle{}: ArticleDelete.action
    # ... les autres opérations du contrat
```

`Api.Handler(op)` est un type dépendant. Dans la branche `OnUpdateArticle`, Bend connaît la signature exacte de l’action.

```bend
def action(context: Controller.SignedIn, fragment: Bool, slug: Api.ArticleSlug,
           submission: Form.Submission<Api.ArticleForm>) -> IO(Api.ArticleEditResponse):
  match submission:
    case Form.Accepted{+input}: update(Draft.prepare(input), input, context, fragment, slug)
    case Form.Rejected{values, errors}:
      do IO<Api.ArticleEditResponse>:
        return rejected(fragment, slug, values, errors)
```

Si tu ajoutes une opération, Bend demande sa branche. Si son paramètre ou sa réponse change de type, Bend indique les appels à adapter. La vue et le contrôleur importent le même contrat. [Bindings](../examples/canonical/RouteBindings.bend) · [Action de mise à jour](../examples/canonical/Controller/Articles/Update.bend)

## Déclarer une limite de saisie

Dans le Journal, `ArticleForm.properties.title.maxLength` fixe la limite à 200 points de code Unicode. BSX applique cette règle aux contrôles de l’éditeur de création et de modification, y compris ceux rendus par un composant. Pour un champ texte, le HTML rendu contient un `pattern` qui compte les points de code et un `maxlength` de 400 unités UTF-16. Ainsi, 200 emojis restent valides. Le décodeur Bend applique la même limite aux requêtes HTTP directes. Le rejet d’un titre composé d’espaces appartient au modèle.

Pour recevoir les erreurs dans le contrôleur, déclare `x-bwf-form-errors: true` sur l’opération URL-encodée. `Form.Rejected` fournit les valeurs soumises et les erreurs par champ. Réaffiche les champs éditables avec `Form.feedback` et garde le mot de passe vide. Une opération qui utilise le comportement par défaut conserve son argument décodé et la réponse 422 automatique du routeur.

Les tableaux de scalaires utilisent plusieurs occurrences de la même clé. Une case booléenne cochée envoie `true` par défaut. Une case décochée omet la clé. Pour permettre un choix explicite entre vrai et faux sur un champ obligatoire, utilise deux radios ou un sélecteur. Les propriétés objet, les valeurs nulles et les fichiers demandent une autre représentation que celle acceptée par le décodeur URL-encodé.

## Ce que fait Bwf avant d’appeler l’action

1. Le routeur choisit le chemin le plus spécifique, puis la méthode HTTP. Une URL inconnue donne 404. Une méthode refusée donne 405 avec l’en-tête `Allow`. Pour réserver un chemin tel que `/articles/new`, le Journal exclut `new` du domaine de la capture qui occupe le même segment.
2. Bwf décode les captures et la query. Un paramètre de query scalaire répété ou invalide donne 400. L’accueil reçoit directement `Api.HomeQuery`, avec un numéro de page facultatif et un filtre de flux énuméré.
3. L’extension OpenAPI `x-bwf-access` choisit le contexte de l’action. `public` fournit la configuration. `visitor` permet de personnaliser l’accueil si un cookie est présent. `session` fournit une session. `signed-in` exige un utilisateur connecté. La sonde `/healthz` et le document OpenAPI restent accessibles quand PostgreSQL est arrêté.
4. Pour un formulaire, Bwf vérifie le type de contenu, la session et le CSRF avant de transmettre les champs décodés. Un jeton invalide donne 403. Sur une action protégée, un visiteur avec un jeton valide est redirigé vers la connexion. Un formulaire incompatible avec son schéma donne 422. Les règles métier, par exemple vérifier que l’utilisateur possède l’article, restent dans l’action. [Session et CSRF](../src/Bwf/Controller.bend) · [Adaptation du contrat](../src/Bwf/Contract.bend)

## Exposer une opération en MCP

Ajoute `x-bwf-mcp: true` à une opération OpenAPI qui déclare un succès JSON. Dans le montage du routeur, passe `Api.mount_mcp(~handler) <> Api.mount(~handler)` comme liste de points d’entrée. Le même `handler` relie les opérations HTTP et les outils MCP aux actions. Configure ensuite le client MCP avec l’URL de ton application suivie de `/mcp`. Le serveur utilise Streamable HTTP et la révision `2025-06-18`.

Le nom de l’outil reprend l’`operationId`. Sa description reprend `summary`, puis `description` si le résumé est vide. Les paramètres de chemin, de query et d’en-tête sont au premier niveau des arguments. Le corps JSON ou les champs du formulaire se placent dans `body`. `bwf check` indique si deux arguments ont le même nom ou si l’opération utilise un format que Bwf ne sait pas exposer.

Le client fournit l’en-tête `Cookie` pour utiliser une session existante et `X-CSRF-Token` si l’opération vérifie le CSRF. Bwf applique les mêmes vérifications que pour une requête HTTP ordinaire. Utilise un client qui peut configurer ces en-têtes pour appeler une opération protégée. Le point d’entrée refuse les requêtes qui portent un en-tête `Origin`.

Le Journal expose `searchArticles`, `article` et `createArticle`. Pour rechercher des articles, envoie par exemple `{"tags":["bend","postgres"]}` à `QUERY /articles` ou passe cet objet dans `arguments.body` à l’outil `searchArticles`. Pour lire un article, passe son `slug` à `article`. Pour publier depuis une session connectée, appelle `createArticle` avec `arguments.body` contenant `title`, `description`, `body` et, éventuellement, `tags`. L’outil renvoie le `slug` du nouvel article. La réponse MCP contient le JSON en texte et, pour un objet, dans `structuredContent`. [Contrat du Journal](../examples/canonical/openapi.yaml) · [Montage du Journal](../examples/canonical/RouteBindings.bend)

## Répondre et rediriger

`Api.ArticleWrite303{Contract.To{Api.ToArticle{slug}}}` construit une redirection 303 vers la page de l’article. `ToArticle` est généré depuis le GET du contrat et exige son type de slug. Les opérations POST ne fournissent aucun constructeur de destination de redirection.

Une réponse HTML porte une vue BSX. Le Journal installe son layout une seule fois avec `Router.dispatch(~Layout.default_layout, Api.mount(~handler), config, request)`. Le layout reçoit le contenu à afficher et produit un document `<html>`. Le framework ajoute les champs CSRF aux formulaires locaux. Une réponse JSON porte la donnée Bend correspondant au schéma. [Layout](../examples/canonical/View/Layout.bsx) · [Routes](../examples/canonical/RouteBindings.bend)

Pour personnaliser l’en-tête du document, placez un `<head>` à la racine de la vue, à côté du contenu. Un groupe BSX `<>…</>` permet de retourner les deux ensemble.

```jsx
<>
  <head>
    <title>{title}</title>
    <meta name="description" content={description} />
  </head>
  <article><h1>{title}</h1></article>
</>
```

Bwf ajoute les éléments du `<head>` de la vue après ceux du layout. Le dernier `<title>` de la vue remplace celui du layout. Si la vue omet le titre, le layout fournit le titre par défaut. Un fragment HTMX renvoie uniquement le contenu visible. [Vue d’article](../examples/canonical/View/Article.bsx)

### Rendre une page autonome

Donnez à la vue un unique élément racine `<html>` pour définir son propre document. Bwf rend alors ce document directement et ajoute le `<!doctype html>`. La règle examine l’arbre HTML de la vue, donc du texte échappé comme `"<html>"` dans un bloc de code suit le rendu habituel.

```jsx
<html lang="fr">
  <head><title>État du service</title></head>
  <body><h1>État du service</h1></body>
</html>
```

Renvoyez cette vue dans le constructeur `text/html` du statut déclaré dans OpenAPI ou avec `Controller.render(view)`. Le choix du fragment HTMX reste explicite. [Vue Swagger](../src/Bwf/SwaggerUi.bsx)

### Personnaliser les pages d’erreur

`Router.dispatch` fournit une page HTML autonome pour une route inconnue et pour les erreurs internes traitées par Bwf. Pour définir les vues de l’application, utilisez `Router.dispatch_with_errors` au montage des routes.

```bend
Router.dispatch_with_errors(~Layout.default_layout,
  ErrorPage.Views{Some{Views.not_found()}, Some{Views.unavailable()}},
  Api.mount(~handler), config, request)
```

Importez `Bwf.ErrorPage`. Utilisez `None{}` pour garder la vue intégrée d’un statut. Une vue personnalisée suit la règle ordinaire du layout. Le Journal utilise son layout pour le `404` et une page autonome pour le `500`. [Vues d’erreur du Journal](../examples/canonical/View/Errors.bsx) · [Montage des routes](../examples/canonical/RouteBindings.bend)

Si `Accept` préfère JSON, Bwf renvoie un objet avec `statusCode` et `message`. Si le client refuse HTML et JSON, Bwf renvoie le message en `text/plain` quand ce format est accepté, puis un corps vide dans les autres cas. Toutes les variantes conservent le statut et portent `Vary: Accept`. Les réponses produites par une action suivent les formats d’OpenAPI. Vous pouvez réutiliser les mêmes vues BSX dans les constructeurs déclarés avec `text/html`. [ADR sur les réponses d’erreur](adr/0007-reponses-erreur-du-framework.md)

### Traiter une lecture SQL dans une action

Utilisez `Action.run` et un bloc `do Action.Task` pour enchaîner des lectures et arrêter l’action sur une réponse typée. OpenAPI génère `attempt_<famille>` à partir d’une réponse `500` compatible et `require_<famille>` lorsque le `404` est également déclaré. Les raccourcis générés prennent en charge les réponses exactes sans en-têtes déclarés, avec un corps `text/plain`, `text/html` ou vide.

- `attempt` extrait la valeur d’une requête réussie. `None{}` et `[]` restent des valeurs valides. Un échec SQL produit la réponse `500` déclarée et journalise le détail.
- `require` traite une lecture facultative dont l’action a besoin. `Some{value}` fournit la valeur à la suite de l’action. `None{}` produit le `404` déclaré et une erreur SQL produit le `500` déclaré.

Pour un schéma d’erreur spécifique, importez `Bwf.Action` et passez vos propres réponses typées à `Action.attempt` ou à `Action.require`. [Lecture d’un article](../examples/canonical/Controller/Articles/Show.bend) · [Lecture d’un profil](../examples/canonical/Controller/Profiles/Show.bend)

## Liens et formulaires dans une vue

```jsx
<a href={url("/article/{slug}")}>Lire</a>
<form method="post" action={url("/article/{slug}/favorite")}>
  <button type="submit">Ajouter aux favoris</button>
</form>
```

Le nom entre accolades désigne une variable Bend. Dans la query, `?{page}&{order}` prend les variables du même nom. `?order={sort_order}` associe la clé publique `order` à une variable locale différente. Une valeur facultative `None{}` omet la clé. Pour un formulaire GET, le navigateur construit la query à partir des contrôles nommés. [Exemple complet avec deux paramètres](../examples/openapi/Article.bsx)

## Servir une page et un fragment avec HTMX

Le layout de Journal charge le client local avec `{Htmx.assets()}` et place `hx-boost="true"` sur le `<body>`. Les liens internes et les formulaires héritent de cet attribut. HTMX utilise leur `href` ou leur `action`. Pour choisir directement une opération, les attributs `hx-get`, `hx-post`, `hx-put`, `hx-patch` et `hx-delete` acceptent `url("…")`. Bwf vérifie le verbe et les paramètres contre le contrat importé. Les mêmes attributs existent avec le préfixe `data-hx-`. Un formulaire avec une destination typée conserve son `action` et sa `method`.

Pour une mutation `POST`, `PUT`, `PATCH` ou `DELETE` protégée par `session` ou `signed-in`, Bwf exige un jeton CSRF même si le contrat ne déclare aucun corps. Le client HTMX de Bwf lit le jeton du document et ajoute `X-CSRF-Token` aux mutations de même origine. Une réponse `303` à une mutation HTMX déclenche une navigation complète via `HX-Redirect`.

Sur une opération avec `x-bwf-htmx: true`, Bwf ajoute le paramètre `fragment: Bool` après le contexte ou après le format si l’opération négocie le contenu. Chaque statut HTML possède un constructeur de page et un constructeur de fragment. Pour le flux du Journal, `Api.Feed200{view}` applique le layout et `Api.Feed200Fragment{body}` rend directement la liste. Les deux passent par le traitement CSRF. L’action renvoie une page complète pour une navigation directe, un lien boosté vers la cible par défaut (`body`) ou une restauration d’historique. La pagination cible `#article-feed` et reçoit le fragment. Bwf ajoute `Vary: HX-Request, HX-History-Restore-Request, HX-Boosted, HX-Target` aux réponses de l’opération.

Le bouton Favori est un formulaire POST. Avec HTMX, le contrôleur renvoie 204 et Auto Refresh met à jour le rendu. L’attribut `hx-push-url="false"` conserve l’adresse du flux et sa position dans l’historique. En navigation classique, le même POST redirige vers l’article. Si une requête HTMX reçoit une redirection de connexion, Bwf envoie `HX-Redirect` afin d’ouvrir la page de connexion dans la fenêtre entière. [Vue du Journal](../examples/canonical/View/Feed.bsx) · [Contrôleur Favori](../examples/canonical/Controller/Articles/Favorites/Add.bend)

Sur un formulaire HTMX, `data-bwf-clear-on-204="body"` demande à Bwf de vider le champ texte nommé `body` après une réponse 204. Bwf compare sa valeur actuelle aux données envoyées par HTMX, ce qui préserve les changements saisis pendant la requête. [Formulaire de commentaire](../examples/canonical/View/Article.bsx)

## Afficher une erreur dans un formulaire HTMX

`Bwf.Alert` sépare le message (`Alert.Success{texte}` ou `Alert.Error{texte}`) de son rendu. `Alert.render` reçoit le message et les attributs de présentation de l’application. Le Journal applique le style `field-error` fourni par UI SDK.

Dans le layout, placez votre alerte de repli dans un `<template>` doté d’un `id`. Sur le formulaire HTMX, indiquez cet identifiant avec `data-bwf-form-error`. Après une réponse d’erreur générale ou une erreur réseau, Bwf affiche l’alerte dans le formulaire qui a envoyé la requête et conserve la saisie. Si la réponse fournit un message `text/plain`, Bwf l’affiche comme texte. À la prochaine tentative, Bwf retire l’alerte précédente. [Layout du Journal](../examples/canonical/View/Layout.bsx) · [Formulaire de commentaire](../examples/canonical/View/Article.bsx)

### Associer une erreur à un champ OpenAPI

Pour un formulaire `Registration`, Bwf génère le type `RegistrationField` et la fonction `error_Registration`. Cette fonction produit une `Form.FieldError<Api.Registration>`. Ajoutez-la à un `Form.State<Api.Registration>` et passez cet état à la vue. Il contient les valeurs du formulaire et les erreurs pour la réponse en cours.

```bend
error = Api.error_Registration(Api.RegistrationFieldPassword{},
  "Use a password of 8 to 256 characters")
state = Form.attach_failure(~Api.Registration, error, Form.State{input, []})
form = AccountView.registration_form(state)
```

Déclarez une réponse `422` HTML dans OpenAPI. Avec `x-bwf-htmx: true`, renvoyez le constructeur de fragment pour HTMX et le constructeur de page pour un POST classique. Bwf associe les erreurs aux attributs `name` des champs et renseigne `aria-invalid` et `aria-describedby`. HTMX conserve la saisie et écarte le message si la valeur a changé après l’envoi.

Dans la vue, `Form.render` applique les erreurs de l’état au formulaire BSX. Pour déplacer un message, entourez le champ d’un élément `data-bwf-field` et choisissez le tag et les classes de l’élément `data-bwf-field-error`. Bwf remplit cet emplacement avec le texte du message. [Vue d’inscription](../examples/canonical/View/Account.bsx)

Définissez le rendu commun des messages dans le fichier de configuration de l’application et passez la fonction à `Router.dispatch_with_form_theme`. Bwf l’applique aux réponses `422` HTML de page et de fragment. Les champs qui déclarent un emplacement local utilisent leur propre balisage. [Configuration de Journal](../examples/canonical/Config.bsx)
