# Du contrat OpenAPI au contrôleur du Journal

Pour suivre une requête, ouvre le contrat et cherche son `operationId`. Par exemple, la soumission de l’éditeur correspond à `POST /editor/{slug}` et à l’opération `updateArticle`. Le contrat déclare le type du slug, le formulaire reçu, les réponses possibles et la politique de session. [Contrat du Journal](../examples/canonical/Application/Journal.openapi.yaml)

## Où brancher l’action

Chaque opération du Journal a son propre fichier sous `Web/Controller/`. Les sous-dossiers regroupent les actions d’une même fonctionnalité. Le module d’assemblage associe chaque opération à la fonction `action` de son contrôleur.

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
def action(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  +form = Draft.normalized(input)
  edit_valid(Draft.valid(form), context, Api.encode_ArticleSlug(slug), form)
```

Si tu ajoutes une opération, Bend demande sa branche. Si son paramètre ou sa réponse change de type, Bend indique les appels à adapter. La vue et le contrôleur importent le même contrat. [Bindings](../examples/canonical/Web/RouteBindings.bend) · [Action de mise à jour](../examples/canonical/Web/Controller/Articles/Update.bend)

## Ce que fait Bwf avant d’appeler l’action

1. Le routeur choisit le chemin le plus spécifique, puis la méthode HTTP. Une URL inconnue donne 404. Une méthode refusée donne 405 avec l’en-tête `Allow`. Pour réserver un chemin tel que `/articles/new`, le Journal exclut `new` du domaine de la capture qui occupe le même segment.
2. Bwf décode les captures et la query. Un paramètre de query scalaire répété ou invalide donne 400. L’accueil reçoit directement `Api.HomeQuery`, avec un numéro de page facultatif et un filtre de flux énuméré.
3. L’extension OpenAPI `x-bwf-access` choisit le contexte de l’action. `public` fournit la configuration. `visitor` permet de personnaliser l’accueil si un cookie est présent. `session` fournit une session. `signed-in` exige un utilisateur connecté. La sonde `/healthz` et le document OpenAPI restent accessibles quand PostgreSQL est arrêté.
4. Pour un formulaire, Bwf vérifie le type de contenu, la session et le CSRF avant de transmettre les champs décodés. Un jeton invalide donne 403. Sur une action protégée, un visiteur avec un jeton valide est redirigé vers la connexion. Un formulaire incompatible avec son schéma donne 422. Les règles métier, par exemple vérifier que l’utilisateur possède l’article, restent dans l’action. [Session et CSRF](../src/Bwf/Controller.bend) · [Adaptation du contrat](../src/Bwf/Contract.bend)

## Répondre et rediriger

`Api.ArticleWrite303{Contract.To{Api.ToArticle{slug}}}` construit une redirection 303 vers la page de l’article. `ToArticle` est généré depuis le GET du contrat et exige son type de slug. Les opérations POST ne fournissent aucun constructeur de destination de redirection.

Une réponse HTML porte une vue BSX. Le Journal installe son layout une seule fois avec `Router.dispatch(~Layout.default_layout, Api.mount(~handler), config, request)`. Le layout reçoit le contenu à afficher et produit un document `<html>`. Le framework ajoute les champs CSRF aux formulaires locaux. Une réponse JSON porte la donnée Bend correspondant au schéma. [Layout](../examples/canonical/Web/View/Layout.bsx) · [Routes](../examples/canonical/Web/RouteBindings.bend)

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

Bwf ajoute les éléments du `<head>` de la vue après ceux du layout. Le dernier `<title>` de la vue remplace celui du layout. Si la vue omet le titre, le layout fournit le titre par défaut. Un fragment HTMX renvoie uniquement le contenu visible. [Vue d’article](../examples/canonical/Web/View/Article.bsx)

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

Importez `Bwf.ErrorPage`. Utilisez `None{}` pour garder la vue intégrée d’un statut. Une vue personnalisée suit la règle ordinaire du layout. Le Journal utilise son layout pour le `404` et une page autonome pour le `500`. [Vues d’erreur du Journal](../examples/canonical/Web/View/Errors.bsx) · [Montage des routes](../examples/canonical/Web/RouteBindings.bend)

Si `Accept` préfère JSON, Bwf renvoie un objet avec `statusCode` et `message`. Si le client refuse HTML et JSON, Bwf renvoie le message en `text/plain` quand ce format est accepté, puis un corps vide dans les autres cas. Toutes les variantes conservent le statut et portent `Vary: Accept`. Les réponses produites par une action suivent les formats d’OpenAPI. Vous pouvez réutiliser les mêmes vues BSX dans les constructeurs déclarés avec `text/html`. [ADR sur les réponses d’erreur](adr/0007-reponses-erreur-du-framework.md)

### Traiter une lecture SQL dans une action

Utilisez `Action.run` et un bloc `do Action.Task` pour enchaîner des lectures et arrêter l’action sur une réponse typée. OpenAPI génère `attempt_<famille>` à partir d’une réponse `500` compatible et `require_<famille>` lorsque le `404` est également déclaré. Les raccourcis générés prennent en charge les réponses exactes sans en-têtes déclarés, avec un corps `text/plain`, `text/html` ou vide.

- `attempt` extrait la valeur d’une requête réussie. `None{}` et `[]` restent des valeurs valides. Un échec SQL produit la réponse `500` déclarée et journalise le détail.
- `require` traite une lecture facultative dont l’action a besoin. `Some{value}` fournit la valeur à la suite de l’action. `None{}` produit le `404` déclaré et une erreur SQL produit le `500` déclaré.

Pour un schéma d’erreur spécifique, importez `Bwf.Action` et passez vos propres réponses typées à `Action.attempt` ou à `Action.require`. [Lecture d’un article](../examples/canonical/Web/Controller/Articles/Show.bend) · [Lecture d’un profil](../examples/canonical/Web/Controller/Profiles/Show.bend)

## Liens et formulaires dans une vue

```jsx
<a href={url("/article/{slug}")}>Lire</a>
<form method="post" action={url("/article/{slug}/favorite")}>
  <button type="submit">Ajouter aux favoris</button>
</form>
```

Le nom entre accolades désigne une variable Bend. Dans la query, `?{page}&{order}` prend les variables du même nom. `?order={sort_order}` associe la clé publique `order` à une variable locale différente. Une valeur facultative `None{}` omet la clé. Pour un formulaire GET, le navigateur construit la query à partir des contrôles nommés. [Exemple complet avec deux paramètres](../examples/openapi/Article.bsx)

## Servir une page et un fragment avec HTMX

Le layout charge le client local avec `{Htmx.assets()}` depuis `src/Bwf/Htmx.bsx`. Un lien ou un formulaire avec `hx-boost="true"` réutilise son `href` ou son `action`. Pour choisir directement une opération, les attributs `hx-get`, `hx-post`, `hx-put`, `hx-patch` et `hx-delete` acceptent `url("…")`. Le verbe et les paramètres sont vérifiés contre le contrat importé.

Sur une opération avec `x-bwf-htmx: true`, Bwf ajoute le paramètre `fragment: Bool` après le contexte ou après le format si l’opération négocie le contenu. Chaque statut HTML possède un constructeur de page et un constructeur de fragment. Pour le flux du Journal, `Api.Feed200{view}` applique le layout et `Api.Feed200Fragment{body}` rend directement la liste. Les deux passent par le traitement CSRF. L’action renvoie une page complète pour une navigation directe ou une restauration d’historique. Bwf ajoute `Vary: HX-Request, HX-History-Restore-Request` aux réponses de l’opération.

Le bouton Favori est un formulaire POST. Avec HTMX, le contrôleur renvoie 204 et Auto Refresh met à jour le rendu. L’attribut `hx-push-url="false"` conserve l’adresse du flux et sa position dans l’historique. En navigation classique, le même POST redirige vers l’article. Si une requête HTMX reçoit une redirection de connexion, Bwf envoie `HX-Redirect` afin d’ouvrir la page de connexion dans la fenêtre entière. [Vue du Journal](../examples/canonical/Web/View/Feed.bsx) · [Contrôleur Favori](../examples/canonical/Web/Controller/Articles/Favorites/Add.bend)
