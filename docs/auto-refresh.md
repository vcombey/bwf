# Auto Refresh

Dans le Journal, ouvrez le même article dans deux fenêtres. Publiez un commentaire dans la première. La seconde reçoit le HTML de l’article sur sa WebSocket et garde le brouillon déjà saisi dans le formulaire. Le serveur effectue le rendu avec la session de chaque lecteur.

## Activer une page

Démarrez l’application avec `Server.serve_with_refresh(~Controller.Config, ~Web.app, ~Controller.database, config, host, port)`. Dans le layout, chargez `AutoRefresh.assets()` depuis `src/Bwf/AutoRefresh.bsx`.

Le contrôleur appelle `AutoRefresh.autoRefreshWith` autour des lectures et du rendu HTML. Utilisez le montage ordinaire `Api.mount(~handler)`. Dans le Journal, la représentation JSON de l’article emprunte son propre chemin. [Contrôleur article](../examples/canonical/Controller/Articles/Show.bend)

```bend
Live.autoRefreshWith(Api.FeedResponse, Refresh.all_changes(_ => True{}),
  Api.FeedUnchanged{}, display(Controller.database(config), Identity.viewer(user), fragment, query))
```

Le prédicat ci-dessus accepte tous les lots pertinents. Chaque lot accepté relance les lectures du bloc et reconstruit le HTML pour chaque abonnement concerné. Même si l’empreinte finale évite un envoi sur la WebSocket, PostgreSQL a collecté les changements et le serveur a effectué le rendu. La réponse typée `FeedUnchanged` permet au framework de terminer un passage écarté par le prédicat.

## Du premier GET au prochain rendu

BWF observe les requêtes TypedSQL exécutées dans le bloc. Après le premier GET, il conserve les dépendances, la requête et l’empreinte du HTML. Les lectures hors du bloc servent par exemple à authentifier le lecteur ou résoudre l’adresse d’un billet. Le navigateur reçoit un identifiant aléatoire qui désigne cet abonnement sur le serveur. Il l’envoie sur la WebSocket avec son empreinte. Une session existante ou, pour un visiteur anonyme, un cookie HttpOnly rattache le GET et la WebSocket au même navigateur.

Quand la révision de l’écoute PostgreSQL et l’empreinte correspondent encore, le serveur reprend directement le relevé initial. Si une écriture a eu lieu entre le rendu et le rattachement, ou si l’écoute est incertaine, il rejoue le GET. Le rejeu traverse le routeur, les contrôles d’accès et les lectures précédant le bloc. Le serveur utilise le GET conservé et les cookies de la connexion. Un passage accepté actualise les dépendances. Un passage écarté garde les dépendances précédentes.

## Une décision typée pour plusieurs tables

`scripts/bwf migrate` installe les triggers après les migrations de l’application. Pour chaque écriture sur une table ordinaire des schémas applicatifs, PostgreSQL enregistre les lignes complètes avant et après dans `bwf_runtime.change_notifications`. Un rollback annule aussi cet enregistrement. Au commit, `NOTIFY` transmet une référence au serveur. Une écriture ultérieure purge les entrées de plus de 30 secondes.

Le générateur de `Bwf.Db` construit les modèles, leurs décodeurs et la correspondance entre table et type de ligne depuis le catalogue PostgreSQL. `Db.row_type(Db.table.Article{})` correspond à `Db.Article`. Une insertion donne `Insert{new}`, une modification donne `Update{old, new}` et une suppression donne `Delete{old}`.

```bend
batch = Refresh.both(~Db.change_list(Db.table.Article{}), ~Db.change_list(Db.table.ArticleComment{}),
  Db.changes(Db.table.Article{}), Db.changes(Db.table.ArticleComment{}))
Refresh.filter_batch(~ArticleBatch, batch, changes => should_refresh(address, article, changes))
```

Le prédicat reçoit deux listes. La première contient des opérations sur des articles, la seconde des opérations sur des commentaires. Un commentaire déplacé concerne les pages de ses deux articles. Un lot peut contenir plusieurs transactions. Une table lue sans filtre, un changement trop volumineux, une opération par instruction ou une référence périmée provoque un rendu conservateur.

## Pages et fragments HTMX

Le premier GET d’une page couvre son contenu inclus. Pour obtenir une région autonome, son propre GET HTMX doit passer par le bloc suivi et rendre une réponse fragment. Une racine unique avec un identifiant stable reçoit le marqueur pour le remplacement extérieur. Pour un contenu sans cette racine, BWF place un marqueur au début des enfants de la cible. La pagination peut ainsi rendre et abonner sa nouvelle liste en un seul GET. L’onglet multiplexe ces abonnements sur une WebSocket et retire ceux dont la cible disparaît. Morphdom conserve les champs en cours d’édition.

Les abonnements sont locaux au processus. Derrière plusieurs instances, dirigez le GET et la WebSocket du lecteur vers le même processus. Un abonnement absent ou expiré entraîne un rechargement pour recevoir un nouvel identifiant.

## Déploiement et vérification

Derrière un reverse proxy HTTPS, définissez `BWF_PUBLIC_ORIGIN` à l’origine publique exacte, par exemple `https://journal.example.org`. Transmettez l’upgrade WebSocket sur `/_bwf/live` et autorisez les connexions longues. En développement HTTP direct, le serveur vérifie l’origine du navigateur par rapport à l’en-tête Host. Un processus partage une connexion PostgreSQL LISTEN et accepte jusqu’à 256 connexions actives, avec au plus 256 abonnements par connexion.

Si le serveur et les migrations utilisent des rôles différents, accordez `USAGE` sur `bwf_runtime` et `SELECT` sur `bwf_runtime.change_notifications` au rôle serveur de confiance qui peut lire les lignes complètes de l’application. Sans cet accès, BWF rafraîchit les vues concernées à partir du nom de la table.

Dans l’onglet Réseau du navigateur, choisissez le filtre WS et ouvrez un article. L’ouverture reçoit le statut 101. Publiez un commentaire depuis une autre fenêtre et inspectez les messages de la connexion pour lire le HTML reçu. Un onglet qui consulte le flux d’articles conserve son abonnement et sa pagination.

`scripts/bwf test` vérifie les lectures conditionnelles, les transactions annulées, le filtrage des changements, les deux modes de fragment et le rattrapage après reconnexion. Pour le test navigateur, démarrez le Journal sur une base de test, ouvrez-le avec Playwright CLI, puis lancez `playwright-cli run-code --filename=tests/auto_refresh_browser.js`. Le scénario crée deux utilisateurs et onze articles. [Capture des lignes et référence dans le fork IHP](https://github.com/vcombey/ihp/blob/5828be12b5ed57286531f9dce281004e4538c403/ihp/IHP/AutoRefresh.hs#L487)

Sur la fixture native `tests/LiveViews.bend`, `playwright-cli run-code --filename=tests/live_subscriptions_browser.js` vérifie les messages d’abonnement pendant un échange HTMX et une reconnexion.
