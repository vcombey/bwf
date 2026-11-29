# Auto Refresh

Dans le Journal, un article ouvert reçoit les nouveaux commentaires et les changements du titre ou du compteur de favoris. Le flux garde sa pagination et met à jour la liste affichée. Chaque navigateur relit les données avec sa propre session. Un lecteur peut donc voir le compteur augmenter tout en gardant son propre état « Favori ».

## Activer une page

Démarrer le serveur avec `Server.serve_with_refresh(~Controller.Config, ~Web.app, ~Controller.database, config, host, port)`. Ajouter `{AutoRefresh.assets()}` au layout en important `src/Bwf/AutoRefresh.bsx`. Le client et morphdom sont servis depuis le répertoire statique généré par `scripts/bwf`. Une page complète peut utiliser Auto Refresh indépendamment de HTMX.

Dans la vue, déclarer les sujets qui doivent déclencher sa relecture.

```jsx
<>
  {AutoRefresh.page("articles comments")}
  <h1>{title}</h1>
  {comments}
</>
```

Le client relit l’URL courante en GET, actualise le titre du document et applique morphdom au corps de la page. Les contrôles en cours d’édition, les valeurs modifiées et les sélections de fichiers sont conservés. Les champs cachés, notamment le jeton CSRF, suivent la réponse serveur. L’événement DOM `bwf:refresh` permet de réinitialiser un composant après une mise à jour.

## Activer un fragment HTMX

Pour un remplacement `outerHTML`, le composant renvoie son propre conteneur. Donner à chaque instance un identifiant unique et stable, même lorsque plusieurs fragments sont affichés sur la même page.

```bend
AutoRefresh.fragment("article-feed", feed_url, "articles favorites", cards)
```

Pour un remplacement `innerHTML`, le conteneur possède déjà son identifiant dans la page. Placer le marqueur renvoyé par `contents` directement parmi ses enfants.

```bend
AutoRefresh.contents(comments_url, "comments", comment_list)
```

L’URL fournie est le **GET de lecture** de cette instance et inclut ses filtres et sa pagination. Le client envoie `HX-Request: true` et `HX-Target` avec l’identifiant du conteneur. Une opération Bwf avec `x-bwf-htmx: true` peut ainsi renvoyer directement son constructeur de fragment. Si une mutation POST remplace le composant, le nouveau rendu peut désigner le GET à relire pour les mises à jour suivantes. Le retrait du conteneur annule sa lecture en cours.

## Publier un changement depuis PostgreSQL

Les sujets sont déclarés explicitement dans les vues et dans les triggers de l’application. Un trigger appelle par exemple `pg_notify('bwf_auto_refresh', 'comments')`. PostgreSQL délivre la notification après le commit, y compris pour les écritures SQL effectuées hors de Bwf. La migration du Journal couvre les articles, les favoris, les commentaires, les abonnements et les profils. [Migration du Journal](../examples/canonical/Application/Migrations/004_auto_refresh.sql)

Un sujet est un **nom public d’invalidation** de 1 à 63 caractères parmi `a-z`, `0-9`, `_` et `-`. Chaque client connecté au flux peut observer ces noms et les instants de modification. Réserver le canal aux catégories de changements dont cette activité peut être publique. Les lignes, identifiants de session et contenus privés sont lus uniquement par les routes GET avec leurs contrôles d’accès habituels.

## Transport et reprise

Un onglet utilise un flux `GET /_bwf/auto-refresh` pour toutes ses vues actives. Chaque processus de serveur utilise une connexion PostgreSQL `LISTEN` partagée pour sa base. Le serveur accepte jusqu’à 256 flux simultanés par processus. Configurer le reverse proxy pour transmettre `text/event-stream` en continu et autoriser les connexions longues. Le serveur envoie un commentaire de maintien de connexion toutes les dix secondes.

L’établissement ou le rétablissement du flux déclenche une relecture des vues présentes afin de couvrir les changements intervenus pendant la coupure. Les notifications rapprochées sont regroupées. Une interaction HTMX en cours a priorité sur une relecture automatique. Quand le dernier fragment disparaît, l’onglet ferme son flux. [Design Auto Refresh du fork IHP](https://github.com/vcombey/ihp/blob/55161b7bd6124697768bbb4fd8ffb7727c2be333/Guide/auto-refresh.markdown)

## Vérifier

`scripts/bwf test` lance le test des transactions et du flux SSE avec PostgreSQL. Pour l’essai navigateur, démarrer le Journal sur une base de test, ouvrir son URL avec Playwright CLI, puis lancer `playwright-cli run-code --filename=tests/auto_refresh_browser.js`. Le scénario crée deux utilisateurs et onze articles dans cette base.
