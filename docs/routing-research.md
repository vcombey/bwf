# Recherche sur le routage typé

Cette note conserve les pistes explorées avant la migration. Le Journal utilise désormais son contrat OpenAPI pour les 28 opérations, les URL BSX, les entrées et les réponses. Les bindings reposent sur le type dépendant `Handler(op)`. [Contrat actuel](../examples/canonical/Application/Journal.openapi.yaml) · [Bindings](../examples/canonical/Web/RouteBindings.bend) · [Guide des contrôleurs](controller.md)

## Servant

Une API est un type Haskell. `:>` compose les éléments d’une opération et `:<|>` réunit les opérations. `Capture "id" ArticleId` décrit un segment du chemin, `QueryParam "page" Int` un paramètre de query facultatif et `ReqBody '[JSON] EditArticle` un corps JSON. Le verbe final précise la méthode, les formats de réponse et le type retourné. Le même type fournit les signatures du serveur et du client. Pour le serveur, les trois combinateurs de l’exemple donnent respectivement des arguments `ArticleId`, `Maybe Int` et `EditArticle`. [Types d’API](https://docs.servant.dev/en/0.20.3.0/tutorial/ApiType.html) · [Arguments du serveur](https://docs.servant.dev/en/0.20.3.0/tutorial/Server.html#from-combinators-to-handler-arguments) · [Client](https://docs.servant.dev/en/0.20.3.0/tutorial/Client.html)

`safeLink` vérifie à la compilation que la destination appartient à l’API. La fonction obtenue prend les valeurs des captures et les paramètres de query retenus pour le lien. Le combinateur du corps est transparent pour la construction du lien, de sorte qu’une URL de soumission peut être produite avant de disposer des données du formulaire. [API de Servant.Links](https://hackage-content.haskell.org/package/servant-0.20.3.0/docs/Servant-Links.html#v:safeLink) · [Implémentation de Servant.Links](https://hackage-content.haskell.org/package/servant-0.20.3.0/docs/src/Servant.Links.html)

`NamedRoutes` permet de déclarer les opérations comme des champs d’enregistrements et de les imbriquer sous un préfixe ou une capture partagée. Le serveur associe ses actions par nom de champ. `fieldLink` produit le lien à partir d’un champ, et `allFieldLinks` donne l’enregistrement des liens. [API par enregistrements](https://docs.servant.dev/en/0.20.3.0/cookbook/named-routes/NamedRoutes.html) · [Liens par champ](https://hackage-content.haskell.org/package/servant-0.20.3.0/docs/Servant-Links.html#v:fieldLink)

## Yesod

`mkYesod` exploite la déclaration `parseRoutes`. Une ligne comme `/articles/#Int ArticleR GET POST` spécifie un segment dynamique, un constructeur d’adresse et les deux méthodes admises. Yesod génère le dispatch vers `getArticleR` et `postArticleR`, lesquels reçoivent chacun le segment sous forme d’`Int`. Le constructeur `ArticleR` sert ensuite à construire l’URL dans Hamlet avec `@{ArticleR articleId}`. Il est commun aux deux méthodes. `getUrlRenderParams` ajoute à l’adresse une liste de paramètres de query et effectue l’encodage. [Livre Yesod sur le routage](https://www.yesodweb.com/book/routing-and-handlers)

Le type du formulaire vient de `yesod-form`. Une composition de champs `areq` et `aopt` peut produire un enregistrement métier et le widget d’édition associé. `runFormPost` renvoie le résultat typé, le widget et l’encodage, avec un jeton CSRF intégré. Les formes de résultat distinguent une soumission absente, les données invalides et la réussite. `runInputGet` et `runInputPost` offrent le décodage de données déjà présentées par l’application. [Livre Yesod sur les formulaires](https://www.yesodweb.com/book/forms)

## WebGear

`[route| HTTP.GET /articles/id:ArticleId |]` combine le test de la méthode, le chemin complet et la capture nommée. Le type de capture implémente `FromHttpApiData`. `match` permet de partager un préfixe entre plusieurs routes. Le raccourci `route` assemble les primitives `method`, `path`, `pathVar` et `pathEnd`. [Tutoriel de routage](https://haskell-webgear.github.io/stable/tutorial/request-handling/routing/)

Les middlewares ajoutent des traits typés à la requête. L’action récupère le résultat avec `pick`, par exemple un `ArticleId` associé à `PathVar "id" ArticleId`, un `Maybe Int` associé à une query facultative stricte, ou un corps désérialisé selon son type de média. Le même handler polymorphe peut devenir une application WAI via `toApplication` ou fournir sa description statique via `toOpenApi`. [Traits de requête](https://haskell-webgear.github.io/stable/tutorial/request-handling/request-traits/) · [Génération OpenAPI](https://haskell-webgear.github.io/stable/tutorial/request-handling/api-documentation/)

## OpenAPI 3.1

- Le chemin est une clé de `paths`, par exemple `/articles/{id}`. Chaque capture d’un chemin documenté doit correspondre à un paramètre de même nom avec `in: path` et `required: true`. Une déclaration du paramètre sur le chemin peut servir à toutes ses méthodes. [Gabarits de chemin](https://spec.openapis.org/oas/v3.1.0.html#path-templating) · [Objets de chemin](https://spec.openapis.org/oas/v3.1.0.html#path-item-object) · [Objet paramètre](https://spec.openapis.org/oas/v3.1.0.html#parameter-object)
- Un paramètre comme `page` dans `?page=2` est déclaré avec `in: query` et son schéma. Il est facultatif par défaut. Le nom externe, le type et la sérialisation font partie de la description du paramètre. [Objet paramètre](https://spec.openapis.org/oas/v3.1.0.html#parameter-object)
- Le corps est attaché à l’opération sous `requestBody.content`, avec un schéma par média accepté. `application/json`, `application/x-www-form-urlencoded` et `multipart/form-data` décrivent ainsi trois encodages possibles. `requestBody.required` indique si le corps lui-même doit être présent. [Objet corps de requête](https://spec.openapis.org/oas/v3.1.0.html#request-body-object) · [Objet type de média](https://spec.openapis.org/oas/v3.1.0.html#media-type-object)

Pour un formulaire envoyé par `POST /articles/42?returnTo=feed`, `id` et `returnTo` composent l’URL, tandis que `title` arrive dans le corps. Une opération pourrait accepter à la fois un corps JSON et un corps de formulaire si l’application met effectivement en œuvre les deux formats. [Objet paramètre](https://spec.openapis.org/oas/v3.1.0.html#parameter-object) · [Objet corps de requête](https://spec.openapis.org/oas/v3.1.0.html#request-body-object)

## Piste Bwf avec un contrat de ressource

Cette piste définit une ressource comme un ensemble nommé d’opérations qui partagent une adresse. Elle reprend le constructeur de route de Yesod, l’assemblage par nom de Servant et l’interprétation en document de WebGear. La notation ci-dessous est du pseudo-code de conception pour Bwf. [Routage Yesod](https://www.yesodweb.com/book/routing-and-handlers) · [API nommées Servant](https://docs.servant.dev/en/0.20.3.0/cookbook/named-routes/NamedRoutes.html) · [Interprétation OpenAPI de WebGear](https://haskell-webgear.github.io/stable/tutorial/request-handling/api-documentation/)

```text
api Articles
  resource "/articles/{id}" path {id: ArticleId}
    show   GET  query {page?: U32}                       -> Html
    update POST query {returnTo?: ReturnTo} form Edit    -> Redirect
    patch  PATCH                          json Patch    -> Json<Article>

serve(Articles, {
  show:   ArticleShow.action,
  update: ArticleUpdate.action,
  patch:  ArticlePatch.action
})

url(Articles.show, {id: articleId, page: Some{2}})
url(Articles.update, {id: articleId, returnTo: Some{Feed{}}})
```

L’application utiliserait trois points d’entrée. `api` déclare le contrat, `serve` associe les actions par leur nom et `url` construit un lien ou une destination de formulaire. Le module de contrat fournit les références d’opération aux vues et aux contrôleurs, et le module d’assemblage importe les actions. Une interprétation du contrat par `serve` pourrait aussi produire OpenAPI à partir des mêmes descriptions de transport. [Assemblage actuel de Bwf](../examples/canonical/Web/RouteBindings.bend) · [Types et interprétations de Servant](https://docs.servant.dev/en/0.20.3.0/cookbook/named-routes/NamedRoutes.html) · [Génération OpenAPI de WebGear](https://haskell-webgear.github.io/stable/tutorial/request-handling/api-documentation/)

Le caractère dépendant de l’interface est dans les projections. Pour une opération `op`, `Address(op)` est le type des champs de chemin et de query, `Input(op)` ajoute le corps éventuel, et `Output(op)` détermine la réponse attendue. Appeler `url(Articles.update, ...)` exige l’identifiant de l’article et donne accès à la query facultative. Monter `ArticleUpdate.action` demande aussi un décodeur pour `Edit` et un contrôle de session adapté au formulaire. Les noms, formats et codecs doivent rester accessibles à la génération d’OpenAPI. [Contrat de lien Servant](https://hackage-content.haskell.org/package/servant-0.20.3.0/docs/Servant-Links.html) · [Contrôle de formulaire dans Bwf](../src/Bwf/Router.bend) · [Paramètres et corps OpenAPI](https://spec.openapis.org/oas/v3.1.0.html#operation-object)

Une vérification de faisabilité en Bend porterait sur quatre cas. Le compilateur devrait rejeter un identifiant de type incompatible, une association de handler au mauvais corps et un nom d’opération absent. Un aller-retour entre URL rendue et entrée de dispatch devrait restituer les valeurs du chemin et de la query. Une génération par le préprocesseur pourrait spécialiser chaque opération si les projections de types et du contrat sont difficiles à porter directement dans Bend. Cette piste demande aussi de définir les codecs des types métier qui ont une représentation HTTP propre, comme `ArticleId` et `ReturnTo`. [Exemple de codec dans Servant](https://docs.servant.dev/en/0.20.3.0/cookbook/named-routes/NamedRoutes.html#api-type) · [Exemple de capture dans WebGear](https://haskell-webgear.github.io/stable/tutorial/request-handling/routing/#capturing-path-variables)

## Essais avec Bend 2.0.20

`bend --check-only` accepte un `Request<Operation>` dont les types de chemin et de query sont calculés par deux fonctions à partir de `Operation`. L’essai rejette `Id<"users">` à la place d’`Id<"articles">`. Un `Target<PATCH{}, "edit_article">` est refusé par une fonction réservée à `Target<GET{}, operation>`. Un champ indexé par `"create_comment"` est refusé quand la fonction attend un champ d’`"edit_article"`. Les types dépendent donc de valeurs qui représentent le verbe ou l’opération. Bwf utilise déjà un identifiant indexé par le nom de table dans TypedSQL. [Identifiants TypedSQL](../libs/sql/Sql.bend#L52)

Un autre essai calcule le type d’un argument en parcourant une chaîne littérale. Dans l’essai, un motif contenant `{` demande un `Id<"articles">` et un chemin fixe demande `Unit`. La correspondance entre les noms de types Bend, leurs codecs et les captures d’un DSL complet reste à concevoir. La génération du parseur et du constructeur d’URL à partir d’une déclaration commune suffirait pour exploiter les types indexés. Les essais se limitent à la compilation de courts modules isolés.

## Autres formes d’écriture

- **Combinateurs Bend.** Une valeur structurée compose la méthode, les segments, les paramètres de query et le corps. Les types peuvent dépendre de cette valeur. Cette forme permet de factoriser un morceau d’API comme une fonction Bend, au prix d’une syntaxe plus longue pour les chemins courants.
- **Déclarations compactes.** Une ligne comme `route ShowArticle "GET /articles/{id: Article.Id}"` fournit le nom, le verbe, le chemin et le type de la capture. Des lignes `query` et `form` prolongent le contrat au besoin. `{id: Article.Id}` serait une notation Bwf. L’export OpenAPI écrit `/articles/{id}` et déclare le paramètre `id` à part. [Gabarits de chemin OpenAPI](https://spec.openapis.org/oas/v3.1.2.html#path-templating)
- **OpenAPI comme entrée.** Une application qui possède déjà un contrat public peut partir d’un document OpenAPI et générer ses types et ses liaisons Bend. L’import doit définir quels schémas, formats, encodages et extensions Bwf sait interpréter. [Formats et objets OpenAPI](https://spec.openapis.org/oas/v3.1.2.html#format)

Une destination typée peut conserver sa méthode jusqu’au rendu BSX ou à la redirection. La vérification des champs HTML nécessite aussi de connaître le formulaire auquel ils appartiennent. Un champ littéral dans un formulaire visible au compilateur se vérifie localement. Un champ transmis à un composant séparé peut porter le type du formulaire en paramètre. Dans les deux cas, les données reçues du navigateur restent à décoder et à valider.

## Play et Elm côté vue

**Play.** Avec une déclaration comme `GET /articles/:id controllers.Articles.show(id: Long, page: Option[Int])`, une vue Scala appelle `routes.Articles.show(42L, Some(2))`. La fonction générée vérifie les types de la capture et de la query, puis renvoie un `Call` contenant la méthode et l’URI. Remplacer le préfixe par `/posts` se répercute dans les liens à la recompilation. Renommer l’action en `read` dans le contrôleur et la déclaration fait échouer les vues qui appellent encore `show`. Pour une soumission, le décodeur du corps se choisit dans l’action. Par exemple, `Action(parse.json)` fournit un `JsValue` au contrôleur. [Routage et génération des liens](https://www.playframework.com/documentation/3.0.x/ScalaRouting) · [Décodeurs de corps](https://www.playframework.com/documentation/3.0.x/ScalaBodyParsers)

**Elm.** Avec `Url.Builder` importé sous le nom `Url`, l’expression `Url.absolute [ "articles", String.fromInt id ] [ Url.int "page" 2 ]` construit `/articles/42?page=2` pour `id = 42`. Le compilateur exige un entier pour la valeur passée à `Url.int`. Le segment `"articles"` et la clé `"page"` sont des chaînes libres, donc renommer la clé côté serveur laisse compiler l’ancien lien. La fonction assemble les segments avec `/` et encode les paramètres de query. Pour une soumission, `Http.post` reçoit une URL de type `String` et un corps de type `Body`. Le client peut ainsi associer tout corps à toute URL. [Implémentation de Url.Builder](https://github.com/elm/url/blob/1.0.0/src/Url/Builder.elm) · [Signature de Http.post](https://github.com/elm/http/blob/2.0.0/src/Http.elm#L118-L132)

## Une URL lisible avec un appel Bend ordinaire

**Question.** Peut-on garder le chemin visible dans une vue, avec la méthode, les captures et la query vérifiées, en utilisant uniquement la syntaxe des appels Bend dans les accolades BSX ? Oui pour un chemin littéral dans un catalogue fermé. Deux routes suffisent pour tester la distinction entre opérations. Dans l’essai, GET et POST utilisent le même chemin, GET accepte une page facultative et POST reçoit un formulaire. Servant calcule aussi un type de lien à partir d’une API. Phoenix montre l’intérêt ergonomique d’un chemin écrit dans la vue et documente un avertissement à la compilation pour un chemin inconnu. Son interpolation et son encodage inspirent la présentation du chemin. [Liens Servant](https://hackage-content.haskell.org/package/servant-0.20.3.0/docs/Servant-Links.html) · [Verified Routes de Phoenix](https://www.phoenixframework.org/blog/phoenix-1.7-released)

Trois interfaces possibles pour le même formulaire, illustrées dans la syntaxe publique envisagée. Pour les deux premières, le compilateur BSX doit convertir une destination typée en attribut HTML en vérifiant la méthode. Aujourd’hui il émet directement un champ de type chaîne. [Compilation des attributs](../scripts/Bsx/Forms.bend)

| Formulaire dans la vue | Comment retrouver l’opération | Si le chemin passe de /articles à /posts |
| --- | --- | --- |
| `<form method="post" action={Articles.update(id)}>` | Le symbole Bend désigne l’opération. | Les vues suivent le changement à la recompilation. |
| `<form method="post" action={post("/articles/{id}", id)}>` | Une fonction Bend recherche une opération unique pour POST et ce gabarit. | L’ancien chemin fait échouer la compilation. |
| `<form method="post" action={"/articles/{id}"}>` | BSX doit extraire la variable locale, appeler la fonction précédente et vérifier la destination. | L’ancien chemin fait échouer la compilation si la recherche est obligatoire. |

Dans le deuxième design, les accolades de `"{id}"` désignent le **nom de la capture dans le contrat**. L’argument Bend peut porter un autre nom ou être calculé par une fonction. Ainsi `post("/articles/{id}", article_id(row))` permet à Bend de vérifier la valeur calculée. La troisième interface doit définir elle-même comment désigner cette expression. Une annotation supplémentaire comme `: PostArticle` apporte une identité explicite, mais exige que le nom de l’opération et le gabarit soient cohérents dans la vue.

### Expérience avec le catalogue

L’essai en Bend 2.0.20 décrit les opérations par deux constructeurs `ShowArticle{}` et `UpdateArticle{}`. Une fonction totale `contract(op)` donne leur déclaration. La méthode et le gabarit sont lus dans cette déclaration. La recherche produit une opération unique, un chemin inconnu ou une ambiguïté. Le type de retour de `post` dépend du résultat de cette recherche. Quand il y a une opération unique, il se réduit au type du constructeur de destination correspondant. Le formulaire exige finalement un `PostTarget`. La liaison des contrôleurs est elle aussi une fonction typée sur ces opérations. Le montage HTTP global à partir du même catalogue reste à intégrer au routeur.

Ces expressions sont celles exécutées par le prototype, y compris la conversion explicite en chaîne pour le BSX actuel.

```bend
Route.form(post("/articles/{id}", Routes.ArticleId{"a/b"}))
Route.href(get("/articles/{id}", Routes.ArticleId{"a/b"}, Some{2}))
```

Elles produisent respectivement `/articles/a%2Fb` et `/articles/a%2Fb?page=2`. Le compilateur a rejeté un chemin inconnu, deux opérations POST de même gabarit, un identifiant d’utilisateur, une page de type chaîne et une destination GET passée au formulaire POST. La duplication est détectée ici lors de l’utilisation. Pour garantir aussi la cohérence des routes jamais référencées par la vue, le catalogue complet doit être vérifié au build. Un chemin littéral comme `/articles/new` peut aussi être accepté par un motif comme `/articles/{slug}`. Le Journal déclare déjà GET `/articles/new` et GET `/articles/:id`. Si le domaine de l’identifiant accepte `new`, donner la priorité à la route statique rend le dispatch déterministe mais le lien vers l’article de cet identifiant atteint une autre action. Pour garantir l’aller-retour de chaque lien, il faut garantir des domaines disjoints, réserver cette valeur ou changer un des chemins. [Route statique du Journal](../examples/canonical/Web/RouteBindings.bend#L34) · [Route avec capture](../examples/canonical/Application/Journal.openapi.yaml)

Un essai local a chronométré `bend --check-only` sur deux modules synthétiques identiques sauf pour leur unique appel, avec trois mesures après chauffe et alternance de l’ordre. Pour 2, 16 et 64 opérations, les médianes ont été de 269, 267 et 347 ms avec l’appel nommé, et de 247, 274 et 380 ms avec le chemin littéral. Le temps comprend le démarrage de Bend et ses imports. Une application avec des centaines de vues et d’appels nécessite une mesure dédiée.

### Query, contrôleurs et redirections

Les deux premiers designs peuvent exposer la même destination typée. L’action GET reçoit l’identifiant et la page décodée, l’action POST reçoit l’identifiant et le corps, et une redirection 303 accepte une destination GET. Les bindings importent les actions et les contrats. Une vue importe uniquement les contrats. Le Journal possède déjà des modules distincts pour les routes et les bindings. [Routes du Journal](../examples/canonical/Application/Journal.openapi.yaml) · [Bindings](../examples/canonical/Web/RouteBindings.bend)

Pour une seule query, l’essai accepte `Some{2}` ou `None{}`. Avec plusieurs filtres du même type, une signature positionnelle autorise des inversions silencieuses. Une possibilité est un objet de query construit par des fonctions Bend nommées par champ, dérivées de la déclaration. Une autre est de laisser les clés visibles dans la chaîne et de les résoudre contre le schéma de la query. Dans ce second cas, la recherche de l’opération doit utiliser la méthode et le chemin seuls, puis vérifier les clés indépendamment de leur ordre. Le prototype valide le type de la page et ne met pas encore en œuvre cette seconde écriture. [Paramètres et liens dans Servant](https://hackage-content.haskell.org/package/servant-0.20.3.0/docs/Servant-Links.html)

### Formulaires à travers plusieurs modules

Un `<input name="title">` littéral peut être comparé au schéma de l’action si BSX connaît la destination et les champs autorisés. Le décodeur de corps doit dériver de ce même schéma. Une fonction arbitraire de décodage peut lire une tout autre clé. IHP associe ses helpers de champ au contexte du formulaire, et Yesod associe génération et lecture dans ses formulaires applicatifs. [Formulaires IHP](https://ihp.digitallyinduced.com/Guide/form.html) · [Formulaires Yesod](https://www.yesodweb.com/book/forms)

Dans un second essai BSX, un composant d’un autre module reçoit un `Field<body>` et renvoie un `Controls<body>`. Le formulaire d’édition attend `Controls<EditArticle{}>`. Le compilateur accepte le champ de titre et rejette un composant produisant `Controls<Login{}>`. Le composant accepté rend un véritable `<input name="title" required>`. Les champs témoins sont construits à la main dans cet essai. Pour fournir cette garantie dans Bwf, il faut dériver les champs du schéma, contrôler leur construction et préserver leur type jusqu’à l’insertion dans le formulaire. Un composant autorisé à injecter du HTML arbitraire ou du JavaScript peut ajouter d’autres champs. La présence de tous les champs obligatoires sur chaque branche conditionnelle constitue encore une vérification distincte.

### La garantie d’aller-retour

Un identifiant bien typé a révélé une incohérence concrète dans le prototype. Le constructeur `ArticleId{""}` permet de rendre `/articles/`, puis le même contrôleur GET refuse la capture vide avec `Missing article id`. La signature du codec garantit la forme de ses fonctions. Pour garantir l’aller-retour, tout identifiant constructible doit satisfaire `decode(encode(id)) = Done{id}` dans le contexte d’un segment HTTP. Bwf doit choisir des domaines de valeurs cohérents et vérifier cette propriété pour ses codecs intégrés. Une garantie formelle sur un codec métier arbitraire demanderait une preuve ou une restriction sur les codecs acceptés. Une requête HTTP extérieure reste à valider avant l’action. Le même principe s’applique aux valeurs de query absentes, vides ou répétées. [Encodage et décodage de Bwf](../libs/http/Text.bend)

**Choix proposé.** Commencer avec des fonctions Bend qui acceptent un chemin littéral et des arguments typés. Le constructeur nommé garde son intérêt dans un contrôleur qui redirige et dans une vue qui doit suivre automatiquement les changements de chemin. Les deux peuvent dériver de la même déclaration. Le principal travail d’intégration porte sur le catalogue commun au routeur, le maintien du type de la destination jusque dans BSX et le schéma des champs de formulaire.

### Utiliser la méthode du formulaire et nommer les paramètres de query

L’interface proposée est `<form method="post" action={url("/articles/{id}", id, [Q.Page{page}, Q.Sort{order}])}>`. BSX connaît la méthode littérale en compilant la balise et peut la passer au catalogue. Le chemin reste une chaîne Bend. `Q` est le module importé qui expose les constructeurs de query de l’opération. Le prototype les déclare à la main. Pour l’intégration ils devraient provenir du schéma qui décode aussi la requête. Dans un lien, `href` sélectionne GET. Un formulaire sans méthode utilise GET et le navigateur construit sa query à partir des champs soumis. [Méthode et soumission HTML](https://html.spec.whatwg.org/multipage/form-control-infrastructure.html#attr-fs-method)

L’essai a compilé le code Bend que BSX devrait produire pour le formulaire. Pour un identifiant `a/b`, les deux ordres d’écriture des paramètres produisent la même URL `/articles/a%2Fb?page=2&sort=recent`. Omettre le constructeur `Page` omet la clé. Sur une liste écrite dans la vue, Bend rejette un doublon même si les valeurs sont des variables locales, une valeur de page de type chaîne, un constructeur inconnu et une méthode incompatible avec l’opération choisie. La vérification des doublons inspecte les constructeurs de la liste au niveau des types. L’extraction automatique de la méthode depuis la balise et l’élaboration de l’appel `url` restent à intégrer à BSX.

## Proposition contract-first avec OpenAPI

Le document [articles.openapi.yaml](examples/articles.openapi.yaml) est un exemple autonome pour discuter de l’interface. Il décrit deux opérations sur le même chemin. Le GET rend une page HTML. Le POST reçoit deux paramètres de query facultatifs, lit un formulaire et peut rediriger vers la page. Le choix de la branche OpenAPI 3.1 prolonge le format que le Journal expose aujourd’hui. Actuellement, l’action de documentation assemble à la main la description d’un endpoint JSON. Avec cette proposition, le document écrit par l’application devient l’entrée du build. [Export existant](../examples/canonical/Web/Controller/Api/Docs.bend) · [OpenAPI 3.1.2](https://spec.openapis.org/oas/v3.1.2.html)

### De la spécification au code Bend

1. Le build résout les références et valide le contrat. Bwf demande un `operationId` à chaque opération montée, vérifie l’unicité des symboles Bend après conversion des noms et contrôle les opérations qui se recouvrent. Toutes les opérations, même celles qu’aucune vue ne référence, passent ce contrôle.
2. Un même modèle du contrat produit les types Bend, les codecs HTTP dans les deux sens, les constructeurs de destinations et la table de dispatch. Le build place le code produit dans son répertoire de génération et recompile les vues dépendantes après modification du contrat. La documentation HTTP sert le contrat résolu utilisé pour cette compilation. [Opérations OpenAPI](https://spec.openapis.org/oas/v3.1.2.html#operation-object)
3. L’application écrit un contrôleur par action. Un module d’assemblage lie les opérations aux handlers. La compilation doit exiger exactement un handler de la bonne signature par opération montée. Les vues et les contrôleurs peuvent importer le contrat généré sans importer ce module d’assemblage.

### Interface de la vue et du handler

```jsx
<form method="post" action={url("/articles/{id}?{page}&{order}")}>
  <input name="title" required />
  <button type="submit">Enregistrer</button>
</form>
```

Le chemin OpenAPI est `/articles/{id}`. Le POST déclare séparément `page` et `order` avec `in: query`. Dans le gabarit BSX proposé, `?{page}&{order}` demande d’émettre les deux paramètres depuis les variables Bend de même nom. Si le nom local diffère, la forme explicite `?order={sort_order}` associe la clé HTTP `order` à la variable `sort_order`. Le raccourci est propre à BSX. La notation normalisée pour une expansion query nommée en URI Templates est `{?page,order}`. [RFC 6570, section 3.2.8](https://www.rfc-editor.org/rfc/rfc6570#section-3.2.8)

BSX sélectionne l’opération par la méthode littérale et le chemin, puis vérifie les clés de query indépendamment de leur ordre. Il refuse une clé absente de l’opération, un doublon scalaire ou l’omission d’une clé obligatoire. Il génère un appel Bend avec les variables locales et le codec déclaré par OpenAPI pour chaque clé. Bend vérifie leurs types. Pour une query facultative, `None{}` omet toute la paire. Si toutes sont absentes, l’URL se termine au chemin. Avec `page = Some{2}` et l’ordre récent, l’URL est `/articles/mon-article?page=2&order=recent`. Le titre saisi est envoyé dans le corps du POST.

Un lien `<a href={url("/articles/{id}")}>Lire</a>` utilise la même table avec GET. Une destination nommée comme `ShowArticle.url(id)` permet au contrôleur de produire une redirection qui suit un changement de chemin. Ce gabarit compile depuis une vue qui importe la spécification. [Exemple exécutable](../examples/openapi/Article.bsx) · [Fonctionnement et limites](development.md#openapi-url-templates-in-bsx)

Le module de l’opération expose les types `Query`, `Body` et `Response`. Le handler proposé reçoit le contexte applicatif, un `ArticleId`, la query décodée et le corps validé, puis renvoie `IO(UpdateArticle.Response)`. Ce dernier type offre les statuts applicatifs documentés et leur contenu. Bwf peut exposer un constructeur de redirection vers `showArticle` à partir du lien OpenAPI explicite et construire `Location` depuis la destination GET. Un simple header de format URI décrit une représentation HTTP. C’est la liaison choisie par Bwf avec le GET nommé qui rend la destination interne typée. [Liens de réponse](https://spec.openapis.org/oas/v3.1.2.html#link-object)

### Garanties et choix de génération

- Un composant nommé représentant un identifiant produit un type nominal. Une convention ou une configuration de génération sélectionne les types métier à préserver. Même avec la même représentation HTTP, `UserId` et `ArticleId` peuvent ainsi être distincts en Bend. Le constructeur applicatif d’un identifiant dynamique doit valider les contraintes de chaîne. Les codecs d’entrée et de sortie utilisent les mêmes règles.
- Une propriété facultative et une propriété nullable ont des sens distincts. Dans l’exemple, une query absente devient `None{}` et une query présente est validée avant le handler. Les contraintes numériques ou textuelles sur des données reçues du réseau sont vérifiées lors du décodage. Le typage du formulaire peut vérifier les noms statiques et les composants dont le type conserve le corps attendu. Il faut encore valider la soumission réelle, y compris les champs absents.
- Le couple application/x-www-form-urlencoded et schéma du corps produit les noms de champ et leur décodeur. Pour `additionalProperties: false`, les champs techniques du framework, notamment le jeton CSRF, sont traités par son middleware avant la validation du corps métier. Authentification, autorisations, layout et accès SQL restent du code ou des politiques applicatives. Si ces politiques introduisent d’autres réponses HTTP, le contrat publié doit aussi les décrire.
- La première version couvrirait paramètres scalaires de chemin et de query, énumérations, références locales, formulaires URL-encodés, corps JSON simples, HTML et redirections. Le build doit signaler à leur emplacement les schémas ou styles de sérialisation hors du périmètre pris en charge. La collision entre une route statique et un identifiant de même valeur reste à traiter. L’exemple réserve la valeur `new` dans le domaine d’`ArticleId`. [Sérialisation des paramètres](https://spec.openapis.org/oas/v3.1.2.html#parameter-object) · [Corps de requête](https://spec.openapis.org/oas/v3.1.2.html#request-body-object)

**Validation de l’exemple.** Le document passe `openapi-spec-validator`. Neuf cas JSON Schema ont été vérifiés pour les identifiants, le tri, les limites de page et les propriétés du formulaire. Supprimer l’`operationId` du POST laisse le document valide en OpenAPI. Bwf aurait besoin de sa propre vérification pour garantir le nom du binding. Le compilateur Bwf exige désormais un identifiant unique par opération. Le Journal monte le contrat complet. Les types de réponse, les décodeurs d’entrée et les constructeurs de destination sont générés au build.
