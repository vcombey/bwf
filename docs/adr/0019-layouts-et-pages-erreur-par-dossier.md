# Définir les layouts et les pages d’erreur dans l’arborescence des routes

Un layout et deux vues d’erreur déclarés dans `main.bend` obligent l’application à gérer elle-même les différences entre sections. Bwf détermine les layouts et les pages d’erreur à partir des dossiers de `routes/` lors de la génération du routeur et fournit des valeurs par défaut en leur absence.

Nous reportons les groupes de routes pour que `bwf sync` puisse toujours déduire un emplacement unique à partir du chemin OpenAPI et de la méthode HTTP. Par exemple, `GET /article/{slug}` correspond à `routes/article/_slug/get.bend`.

## Layouts

Chaque dossier peut définir une fonction `layout` dans `layout.bend`. Les layouts s’imbriquent de la racine vers la page. Un layout qui produit un document `<html>` complet devient la racine du document et arrête la composition avec ses parents. Ainsi, `routes/login/layout.bend` peut donner à la page de connexion son propre document. Une navigation GET entre deux racines différentes entraîne un chargement complet. Après une mutation HTMX, une redirection 303 permet de changer de document sans rejouer la mutation. Un POST qui répond directement en HTML garde les scripts du document courant.

Bwf déduit les arguments de la signature. En plus du contenu à encadrer, le layout peut demander la locale, les paramètres typés du chemin jusqu’à son dossier inclus et le contexte de session de la requête. Bwf refuse à la compilation d’associer un layout qui exige `Controller.SignedIn` à une page publique.

Un layout pur renvoie `Html.Html`. Un layout qui lit des données peut renvoyer directement `Action.Task<ErrorPage.Error, Html.Html>`. Bwf exécute la tâche et prend en charge les échecs SQL. Le développeur peut enchaîner les lectures et renvoyer le HTML sans traiter chaque erreur ni construire lui-même la réponse 500. Une panne SQL interrompt la tâche, Bwf la journalise et applique la règle de remontée des erreurs de layout. Une requête réussie sans résultat reste distincte d’une panne.

La signature `IO(Html.Html)` reste disponible pour les effets qui produisent directement du HTML.

## Pages d’erreur

Les fonctions `not_found` dans `not_found.bend` et `error` dans `error.bend` définissent respectivement les pages 404 et 500. Pour une URL inconnue, Bwf cherche la page 404 à partir du dossier le plus proche reconnu dans le chemin, puis remonte vers la racine. Ainsi, `/admin/inconnue` peut conserver la navigation de l’administration et afficher sa propre 404.

La page d’erreur hérite des layouts de son propre emplacement. Si le layout de l’administration échoue, Bwf cherche la page 500 à partir du dossier parent pour éviter de réexécuter le layout en échec. En cas d’échec du layout racine, Bwf sert la vue d’erreur racine seule ou sa page 500 autonome.

Une action peut demander explicitement la page 404 locale si son contrat OpenAPI autorise une réponse HTML de statut 404. Bwf vérifie cette condition à la compilation. Les réponses fournies directement par les actions conservent leur contenu et la négociation des erreurs du framework suit l’[ADR 0007](0007-reponses-erreur-du-framework.md).
