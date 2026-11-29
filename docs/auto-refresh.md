# Auto Refresh

Dans le Journal, ouvrez le même article dans deux fenêtres. Publiez un commentaire dans la première. La seconde reçoit le HTML de l’article sur sa WebSocket et garde le brouillon déjà saisi dans le formulaire. Le serveur effectue le rendu avec la session de chaque lecteur.

## Activer une page

Démarrez l’application avec `Server.serve_with_refresh(~Controller.Config, ~Web.app, ~Controller.database, config, host, port)`. Dans le layout, chargez `AutoRefresh.assets()` depuis `src/Bwf/AutoRefresh.bsx`.

Déclarez `RefreshPolicy.page()` dans le contrôleur du GET qui affiche la page. `Api.mount_with_refresh(~handler, ~watch)` associe ce contrôleur à sa politique. La fonction `watch` renvoie un `Api.Watch(op)` pour chaque opération. Elle reçoit les mêmes arguments typés que l’action. Utilisez `Api.without_watch(op)` pour les opérations sans rafraîchissement. BWF insère le marqueur de page dans la réponse HTML. [Exemple de montage du Journal](../examples/canonical/RouteBindings.bend)

Au premier marqueur, l’onglet ouvre une WebSocket sur `/_bwf/live`. La page et ses fragments y enregistrent chacun leur URL et leur empreinte. BWF peut réutiliser les lectures du premier GET quand l’empreinte et la requête correspondent au rendu conservé et que PostgreSQL n’a signalé aucun changement depuis. Dans les autres cas, BWF rejoue le GET avec les cookies de la connexion et compare le HTML produit avant de l’envoyer. Le rejeu couvre notamment un commit entre le GET et l’abonnement.

## Activer un fragment HTMX

Pour activer uniquement une région, renvoyez `RefreshPolicy.region()` dans le contrôleur. Pour un échange `outerHTML`, donnez un identifiant stable au conteneur et fournissez l’URL qui rend cette instance, avec ses filtres et sa pagination.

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

Les applications existantes peuvent continuer à utiliser `watch_page()` ou les anciens appels `page(topics)`, `fragment(id, url, topics, body)` et `contents(url, topics, body)`.

## Filtrer les changements de lignes

Exécutez `scripts/bwf migrate` pour installer les déclencheurs du framework. Pour les tables ordinaires du schéma courant, PostgreSQL enregistre les lignes avant et après dans `bwf_runtime.change_notifications`. `NOTIFY` transmet une référence que le serveur BWF résout. Les lignes restent dans le schéma privé et sont purgées après 30 secondes à l’occasion d’une écriture ultérieure.

Dans le contrôleur, définissez un décodeur `RefreshPolicy.Rows<table, Row>` pour les champs dont le prédicat a besoin. Passez-le à `RefreshPolicy.filter`, avec une fonction qui reçoit une liste de `Change<table, Row>`. Les constructeurs `Insert`, `Update` et `Delete` exposent respectivement la nouvelle valeur, les deux valeurs et l’ancienne valeur. Le prédicat de l’article utilise les deux valeurs lors d’un changement de slug pour actualiser les abonnements à l’ancienne et à la nouvelle URL. [Politique du contrôleur article](../examples/canonical/Controller/Articles/Show.bend)

Pour prendre une décision sur plusieurs tables, décrivez les lignes de chaque table avec `RefreshPolicy.changes`, combinez-les avec `RefreshPolicy.both`, puis passez le résultat à `RefreshPolicy.filter_batch`. Le prédicat reçoit un couple de listes, chacune typée par sa table et son type de ligne. Une liste est vide si sa table n’a aucun changement dans le lot. Chaque lot regroupe les notifications en attente pour cet abonnement au moment de la décision. [Exemple avec les articles et les commentaires](../tests/LiveViews.bend)

BWF appelle ces prédicats avant de lancer l’action. Une référence expirée, un lot dépassant 64 Kio, un `TRUNCATE` ou un changement sur une dépendance sans filtre déclenche un rendu conservateur. Les tables partitionnées et `bwf_sessions` signalent leurs écritures par instruction. Les notifications PostgreSQL n’arrivent qu’après le commit.

## Comment le serveur suit les lectures

Pendant la compilation, TypedSQL demande à PostgreSQL quelles relations apparaissent dans la requête analysée, y compris dans les jointures, les sous-requêtes et les CTE. Pendant chaque rendu abonné, Bwf enregistre les tables des requêtes effectivement exécutées. Une branche conditionnelle peut donc s’abonner à une table lors d’un rendu puis s’en désabonner au suivant.

`scripts/bwf migrate` installe les triggers de changement dans le schéma courant avec le rôle de migration. Si vos tables résident dans un autre schéma, équipez-les également d’un trigger par instruction appelant `bwf_notify_table_change()`. PostgreSQL signale les écritures après le commit, y compris celles effectuées hors de Bwf. Un rollback ne réveille aucune vue. Une modification d’une autre ligne de la même table peut relancer l’action. La comparaison du HTML évite alors un envoi inutile.

Pour une requête SQL brute dont les lectures sont inconnues, une vue SQL, une table protégée par une politique de sécurité par ligne, un appel à une fonction SQL applicative ou un rendu qui lance une tâche Bend enfant, BWF présente tous les changements de table signalés à la politique du contrôleur. Les noms de table restent côté serveur.

## Déploiement et vérification

Derrière un reverse proxy HTTPS, définissez `BWF_PUBLIC_ORIGIN` à l’origine publique exacte, par exemple `https://journal.example.org`. Transmettez l’upgrade WebSocket sur `/_bwf/live` et autorisez les connexions longues. En développement HTTP direct, le serveur vérifie l’origine du navigateur par rapport à l’en-tête Host. Un processus partage une connexion PostgreSQL LISTEN et accepte jusqu’à 256 connexions actives, avec au plus 256 abonnements par connexion.

Si le serveur et les migrations utilisent des rôles différents, accordez `USAGE` sur `bwf_runtime` et `SELECT` sur `bwf_runtime.change_notifications` au rôle serveur de confiance qui peut lire les lignes complètes de l’application. Sans cet accès, BWF rafraîchit les vues concernées à partir du nom de la table.

Dans l’onglet Réseau du navigateur, choisissez le filtre WS et ouvrez un article. L’ouverture reçoit le statut 101. Publiez un commentaire depuis une autre fenêtre et inspectez les messages de la connexion pour lire le HTML reçu. Un onglet qui consulte le flux d’articles conserve son abonnement et sa pagination.

`scripts/bwf test` vérifie les lectures conditionnelles, les transactions annulées, le filtrage des changements, les deux modes de fragment et le rattrapage après reconnexion. Pour le test navigateur, démarrez le Journal sur une base de test, ouvrez-le avec Playwright CLI, puis lancez `playwright-cli run-code --filename=tests/auto_refresh_browser.js`. Le scénario crée deux utilisateurs et onze articles. [Capture des lignes et référence dans le fork IHP](https://github.com/vcombey/ihp/blob/5828be12b5ed57286531f9dce281004e4538c403/ihp/IHP/AutoRefresh.hs#L487)

Sur la fixture native `tests/LiveViews.bend`, `playwright-cli run-code --filename=tests/live_subscriptions_browser.js` vérifie les messages d’abonnement pendant un échange HTMX et une reconnexion.
