# Du contrat OpenAPI au contrôleur du Journal

Pour suivre une requête, ouvre le contrat et cherche son `operationId`. Par exemple, la soumission de l’éditeur correspond à `POST /editor/{slug}` et à l’opération `updateArticle`. Le contrat déclare le type du slug, le formulaire reçu, les réponses possibles et la politique de session. [Contrat du Journal](../examples/canonical/Application/Journal.openapi.yaml)

## Où brancher l’action

Dans le module d’assemblage, chaque branche associe une opération à une fonction Bend. Voici trois branches du Journal.

```bend
def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnCreateArticle{}: ArticleCreate.action
    case Api.OnUpdateArticle{}: ArticleCreate.update
    case Api.OnDeleteArticle{}: ArticleDelete.action
    # ... les autres opérations du contrat
```

`Api.Handler(op)` est un type dépendant. Dans la branche `OnUpdateArticle`, Bend connaît la signature exacte de l’action.

```bend
def update(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  Api.ArticleForm{title, description, body, tags} = input
  +form = normalized(title, description, body, tags)
  edit_valid(valid(form), context, Api.encode_ArticleSlug(slug), form)
```

Si une opération est ajoutée, Bend demande sa branche. Si son paramètre ou sa réponse change de type, Bend indique les appels à adapter. La vue et le contrôleur importent le même contrat. Seul le module d’assemblage importe les actions, ce qui évite le cycle avec les vues. [Bindings](../examples/canonical/Web/RouteBindings.bend) · [Action de mise à jour](../examples/canonical/Web/Controller/Articles/Create.bend)

## Ce que fait Bwf avant d’appeler l’action

1. Le routeur choisit le chemin le plus spécifique, puis la méthode HTTP. Une URL inconnue donne 404. Une méthode refusée donne 405 avec l’en-tête `Allow`. Pour réserver un chemin tel que `/articles/new`, le Journal exclut `new` du domaine de la capture qui occupe le même segment.
2. Bwf décode les captures et la query. Un paramètre de query scalaire répété ou invalide donne 400. L’accueil reçoit directement `Api.HomeQuery`, avec un numéro de page facultatif et un filtre de flux énuméré.
3. L’extension OpenAPI `x-bwf-access` choisit le contexte de l’action. `public` fournit la configuration. `visitor` permet de personnaliser l’accueil si un cookie est présent. `session` fournit une session. `signed-in` exige un utilisateur connecté. La sonde `/healthz` et le document OpenAPI restent accessibles quand PostgreSQL est arrêté.
4. Pour un formulaire, Bwf vérifie le type de contenu, la session et le CSRF avant de transmettre les champs décodés. Un jeton invalide donne 403. Sur une action protégée, un visiteur avec un jeton valide est redirigé vers la connexion. Un formulaire incompatible avec son schéma donne 422. Les règles métier, par exemple vérifier que l’utilisateur possède l’article, restent dans l’action. [Session et CSRF](../src/Bwf/Controller.bend) · [Adaptation du contrat](../src/Bwf/Contract.bend)

## Répondre et rediriger

`Api.ArticleWrite303{Contract.To{Api.ToArticle{slug}}}` construit une redirection 303 vers la page de l’article. `ToArticle` est généré depuis le GET du contrat et exige son type de slug. Les opérations POST ne fournissent aucun constructeur de destination de redirection.

Une réponse HTML porte le titre et le contenu BSX. Le Journal installe son layout une seule fois avec `Router.dispatch(~Layout.default_layout, Api.mount(~handler), config, request)`. Le framework rend le document et ajoute les champs CSRF des formulaires locaux. Une réponse JSON porte la donnée Bend correspondant au schéma. Pour la liste des articles, TypedSQL vérifie aussi que le SELECT remplit les champs de `Api.ArticleSummary`. [Layout](../examples/canonical/Web/View/Layout.bsx) · [Requête SQL](../examples/canonical/Application/Articles.bend) · [Réponse JSON](../examples/canonical/Web/Controller/Api/Articles.bend)

## Liens et formulaires dans une vue

```jsx
<a href={url("/article/{slug}")}>Lire</a>
<form method="post" action={url("/article/{slug}/favorite")}>
  <button type="submit">Ajouter aux favoris</button>
</form>
```

Le nom entre accolades désigne une variable Bend. Dans la query, `?{page}&{order}` prend les variables du même nom. `?order={sort_order}` associe la clé publique `order` à une variable locale différente. Une valeur facultative `None{}` omet la clé. Pour un formulaire GET, le navigateur construit la query à partir des contrôles nommés. [Exemple complet avec deux paramètres](../examples/openapi/Article.bsx)
