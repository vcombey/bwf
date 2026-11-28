# Comprendre les contrôleurs du Journal

Pour voir où arrive une requête, commence par `routes()` dans `Web/RouteBindings.bend`. Les chemins sont déclarés dans `Web/Routes.bend`. Sous `Web/Controller/`, chaque action a son fichier dans le dossier de sa rubrique. Par exemple, `Articles/Create.bend` publie un article et `Account/Login.bend` connecte un utilisateur. [Liaisons du Journal](../examples/canonical/Web/RouteBindings.bend#L22)

## Le parcours d’une requête

1. Au démarrage, `main` lit `DATABASE_URL` et donne au serveur une configuration qui contient aussi le chemin de connexion et le réglage `Secure` des cookies. [Démarrage du Journal](../main.bend#L8)
2. À chaque requête, le routeur sélectionne le chemin, puis la méthode. Un chemin inconnu donne `404`. Une méthode refusée donne `405` avec les méthodes acceptées dans `Allow`. Les routes de même motif partagent leurs méthodes. Place les chemins fixes avant les motifs dynamiques qui pourraient aussi les reconnaître, par exemple `/articles/new` avant `/articles/:id`. [Sélection des routes](../src/Bwf/Router.bend#L59)
3. La liaison choisie détermine ce que Bwf prépare avant d’appeler l’action. La sonde `/healthz`, la documentation OpenAPI et la feuille CSS répondent indépendamment de PostgreSQL. L’accueil et l’API d’articles consultent PostgreSQL pour charger les articles sans demander de session. [Liaisons du Journal](../examples/canonical/Web/RouteBindings.bend#L22)

## Le layout par défaut

Le Journal déclare son layout une seule fois, dans l’appel à `Router.dispatch`.
Le layout reçoit le titre et le contenu de la page, puis construit le document HTML complet. [Assemblage du Journal](../examples/canonical/Web/RouteBindings.bend#L39) · [Layout BSX](../examples/canonical/Web/View/Layout.bsx#L6)

```text
Router.dispatch(~Layout.default_layout, routes(), config, request)
```

Chaque page a son fichier dans `Web/View/`. Une vue comme `Editor.page` renvoie
le balisage du formulaire. L’action appelle
`Controller.render("Write an article", Editor.page())`. Bwf applique
le layout et sérialise le document après l’exécution de l’action. Les cookies
et les autres en-têtes sont transmis à la réponse HTTP. [Vue de l’éditeur](../examples/canonical/Web/View/Editor.bsx#L7) · [Rendu dans Bwf](../src/Bwf/Controller.bend#L35)

Les helpers JSON, texte et redirection produisent des réponses HTTP directes.
`Controller.raw` permet aussi de retourner une réponse HTTP construite ailleurs,
par exemple la feuille CSS ou un fragment HTML. Le traitement reprend le
principe du layout d’application d’IHP. [Layouts IHP](https://ihp.digitallyinduced.com/Guide/view.html#layouts)

## Déclarer et lier une route

Les cinq liaisons couvrent les usages du Journal.

| Liaison | Ce que reçoit l’action |
| --- | --- |
| `Router.handled_by` | La configuration et les paramètres du chemin. |
| `Router.with_session` | Un contexte de session, éventuellement anonyme, et les paramètres. Bwf peut créer la session pour afficher un formulaire. |
| `Router.signed_in` | Un contexte contenant l’identifiant de l’utilisateur connecté, et les paramètres. Un visiteur est redirigé vers la connexion. |
| `Router.form` | Un contexte de session, les paramètres et un formulaire typé. La session doit exister et le CSRF doit être valide. |
| `Router.signed_in_form` | Un utilisateur connecté, les paramètres et un formulaire typé. Avec un CSRF valide, un visiteur anonyme est redirigé vers la connexion. |

Par exemple, la déclaration de publication relie `POST /articles` à l’action de `Controller/Articles/Create.bend`. `Unit` indique que la route ne capture aucun paramètre dans le chemin. Le formulaire a son propre type, `ArticleForm`.

```text
Router.signed_in_form(
  ~Unit,
  ~ArticleCreate.ArticleForm,
  ~Routes.create_article(),
  ~ArticleCreate.decode_form,
  ~ArticleCreate.action
)
```

Les arguments `~` sont les types, valeurs et fonctions que Bend spécialise à la compilation. Les routes servent aussi à générer les liens, les redirections et les attributs `action` des formulaires. Les URL restent déclarées dans `Routes.bend`. [Déclaration de `POST /articles`](../examples/canonical/Web/Routes.bend#L14) · [Formulaire BSX](../examples/canonical/Web/View/Editor.bsx)

### Les formulaires BSX et le CSRF

Écris le formulaire en BSX et utilise le chemin de sa route dans `action`.
Sur une page rendue avec une session, Bwf ajoute le champ `_csrf` aux
formulaires POST qui soumettent vers l’application. Le routeur vérifie ce jeton
à la soumission. Les formulaires GET et les destinations externes conservent
leur balisage. [Formulaire de publication](../examples/canonical/Web/View/Editor.bsx#L7) · [Protection CSRF](../src/Bwf/Csrf.bend)

### Importer une route depuis BSX

`Routes.bend` expose les méthodes, les chemins et les types des paramètres d’URL. Ses dépendances se limitent aux primitives de routage et, si nécessaire, à des types de données partagés. Les vues importent ce module pour construire leurs URL. L’association entre une route, sa politique d’accès et son action se fait dans `RouteBindings.bend`, le point d’assemblage.

```mermaid
flowchart TD
    C["RouteBindings.bend"] --> R["Routes.bend"]
    C --> A["Actions dans Controller/"]
    C --> L["View/Layout.bsx"]
    A --> R
    A --> V["Pages dans View/"]
    L --> R
    V --> R
```

Les flèches représentent les imports. Importer une action qui affiche l’éditeur depuis `Routes.bend` fermerait la boucle `Routes → Controller/Articles/Editor → View/Editor → Routes`. Si une vue et une action ont besoin d’un même type de formulaire, place ce type dans un module de données qu’elles peuvent importer toutes les deux. [Imports de l’éditeur](../examples/canonical/Web/View/Editor.bsx#L1) · [Liaisons du Journal](../examples/canonical/Web/RouteBindings.bend#L22)

## Publier un article

1. Bwf lit le corps du formulaire. Un type de contenu ou un encodage invalide donne `400`.
2. Bwf retrouve une session existante et vérifie le jeton CSRF. Une session absente ou un jeton invalide donne `403`.
3. Bwf vérifie que la session est connectée. Avec un CSRF valide et une session anonyme, il répond `303` vers la page de connexion.
4. Le décodeur du Journal transforme les champs en `ArticleForm`. L’action vérifie les limites du titre et du corps, puis exécute un bloc `sql """…"""` avec l’identifiant de l’auteur. Bwf obtient la connexion depuis le contexte et vérifie les expressions interpolées à la compilation. Si les champs sont invalides, la réponse est `422`. Après création, la réponse redirige vers l’article en `303`. [Bloc SQL de publication](../examples/canonical/Web/Controller/Articles/Create.bend#L28)

Le même contrôle de connexion s’applique à la suppression. Le droit de supprimer **cet article** reste une règle du Journal. La requête SQL filtre sur l’identifiant de l’article et de l’auteur. Un article absent ou appartenant à quelqu’un d’autre donne `404`. [Requête SQL de suppression](../examples/canonical/Web/Controller/Articles/Delete.bend)

Pour les comptes, le Journal choisit comment lire et enregistrer les utilisateurs. Quand les identifiants sont validés, `Controller.sign_in` remplace la session et pose le nouveau cookie. À la déconnexion, `Controller.sign_out` révoque la session et expire le cookie. [Action de connexion](../examples/canonical/Web/Controller/Account/Login.bend#L24) · [Gestion des cookies de connexion](../src/Bwf/Controller.bend#L168)

## Lire le code Bend

- `IO(Controller.Response)` représente une action qui peut accéder à la base avant de produire une page ou une réponse HTTP directe. Le routeur transforme son résultat en `Http.Response` pour le serveur.
- `Result<&2, &2, String, A>` contient une réussite `Done{valeur}` ou un échec `Fail{message}`. Pour une recherche par clé primaire avec le DSL SQL, `Done{None{}}` signifie que la ligne est absente. [Action d’affichage](../examples/canonical/Web/Controller/Articles/Show.bend#L8)
- `Maybe<&2, String>` représente une valeur facultative. `Some{id}` contient un identifiant et `None{}` indique son absence.
- `+`, comme dans `+fields`, permet de réutiliser une donnée. Une liaison `~handler` fournit au compilateur une fonction fermée pour qu’elle soit réutilisable par le serveur.

Le principe reprend les déclarations de routes et les vérifications avant action d’IHP. Dans Bwf, la liaison explicite indique aussi quel contexte et quel formulaire le type de l’action exige. [Guide de routage IHP](https://ihp.digitallyinduced.com/Guide/routing.html) · [Guide des contrôleurs IHP](https://ihp.digitallyinduced.com/Guide/controller.html)
