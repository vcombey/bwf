# Auto Refresh

Dans le Journal, ouvrez le même article dans deux fenêtres. Publiez un commentaire dans la première. La seconde reçoit le HTML de l’article sur sa WebSocket et garde le brouillon déjà saisi dans le formulaire. Le serveur effectue le rendu avec la session de chaque lecteur.

## Activer une page

Démarrez l’application avec `Server.serve_with_refresh(~Controller.Config, ~Web.app, ~Controller.database, config, host, port)`. Dans le layout, chargez `AutoRefresh.assets()` depuis `src/Bwf/AutoRefresh.bsx`. Marquez la page dans sa vue.

```jsx
<>
  {AutoRefresh.watch_page()}
  <h1>{title}</h1>
  {comments}
</>
```

Au premier marqueur, l’onglet ouvre une WebSocket sur `/_bwf/live`. La page et ses fragments y enregistrent chacun leur URL et leur empreinte. Le serveur utilise les cookies de la connexion pour exécuter chaque action. Il rappelle directement l’action de lecture. L’empreinte du HTML déjà livré, calculée après l’insertion des jetons CSRF, permet de rattraper un changement entre le rendu HTTP et l’ouverture de la socket. Si le rendu est identique, le serveur garde la connexion silencieuse.

## Activer un fragment HTMX

Pour un échange `outerHTML`, donnez un identifiant stable au conteneur et fournissez l’URL qui rend cette instance, avec ses filtres et sa pagination.

```bend
AutoRefresh.watch_fragment("article-feed", feed_url, cards)
```

Pour `innerHTML`, marquez le contenu renvoyé et donnez un identifiant au conteneur qui l’accueille.

```jsx
<div id="comments">
  {AutoRefresh.watch_contents(comments_url, comment_list)}
</div>
```

Chaque fragment actif a un identifiant d’abonnement sur la WebSocket de l’onglet. Le serveur appelle le GET correspondant en interne avec `HX-Request` et `HX-Target`. Une modification de la base peut ainsi produire directement un message texte contenant l’identifiant, l’empreinte et le HTML du fragment. Le client applique morphdom, conserve les champs en cours d’édition et émet `bwf:refresh`. Une interaction HTMX garde la priorité. Une pagination remplace l’abonnement concerné. Retirer un conteneur annule son abonnement. Après une reconnexion, l’onglet réinscrit les vues encore présentes avec leurs dernières empreintes.

Les anciens appels `page(topics)`, `fragment(id, url, topics, body)` et `contents(url, topics, body)` fonctionnent aussi. Le serveur détermine maintenant les dépendances pendant l’exécution de l’action.

## Comment le serveur suit les lectures

Pendant la compilation, TypedSQL demande à PostgreSQL quelles relations apparaissent dans la requête analysée, y compris dans les jointures, les sous-requêtes et les CTE. Pendant chaque rendu abonné, Bwf enregistre les tables des requêtes effectivement exécutées. Une branche conditionnelle peut donc s’abonner à une table lors d’un rendu puis s’en désabonner au suivant.

`scripts/bwf migrate` installe les triggers de changement dans le schéma courant avec le rôle de migration. Si vos tables résident dans un autre schéma, équipez-les également d’un trigger par instruction appelant `bwf_notify_table_change()`. PostgreSQL signale les écritures après le commit, y compris celles effectuées hors de Bwf. Un rollback ne réveille aucune vue. Une modification d’une autre ligne de la même table peut relancer l’action. La comparaison du HTML évite alors un envoi inutile.

Pour une requête SQL brute dont les lectures sont inconnues, une vue SQL, une table protégée par une politique de sécurité par ligne, un appel à une fonction SQL applicative ou un rendu qui lance une tâche Bend enfant, Bwf adopte un suivi conservateur et réagit à tout changement de table signalé. Les noms de table restent côté serveur.

## Déploiement et vérification

Derrière un reverse proxy HTTPS, définissez `BWF_PUBLIC_ORIGIN` à l’origine publique exacte, par exemple `https://journal.example.org`. Transmettez l’upgrade WebSocket sur `/_bwf/live` et autorisez les connexions longues. En développement HTTP direct, le serveur vérifie l’origine du navigateur par rapport à l’en-tête Host. Un processus partage une connexion PostgreSQL LISTEN et accepte jusqu’à 256 connexions actives, avec au plus 256 abonnements par connexion.

Dans l’onglet Réseau du navigateur, choisissez le filtre WS et ouvrez un article. L’ouverture reçoit le statut 101. Publiez un commentaire depuis une autre fenêtre et inspectez les messages de la connexion pour lire le HTML reçu. Un onglet qui consulte le flux d’articles conserve son abonnement et sa pagination.

`scripts/bwf test` vérifie les lectures conditionnelles, les transactions annulées, les rendus identiques, les deux modes de fragment et le rattrapage après reconnexion. Pour le test navigateur, démarrez le Journal sur une base de test, ouvrez-le avec Playwright CLI, puis lancez `playwright-cli run-code --filename=tests/auto_refresh_browser.js`. Le scénario crée deux utilisateurs et onze articles. [Implémentation de référence du fork IHP](https://github.com/vcombey/ihp/blob/55161b7bd6124697768bbb4fd8ffb7727c2be333/ihp/IHP/AutoRefresh.hs)

Sur la fixture native `tests/LiveViews.bend`, `playwright-cli run-code --filename=tests/live_subscriptions_browser.js` vérifie les messages d’abonnement pendant un échange HTMX et une reconnexion.
