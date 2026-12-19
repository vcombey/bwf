# Auto Refresh

Une page rendue par le serveur répond à une question qui dépend du lecteur, de l’URL et des données au moment du GET. Auto Refresh permet de poser à nouveau cette question pendant que la page est ouverte. Le contrôleur qui a produit le premier HTML sait déjà quelles lignes afficher, dans quel ordre et avec quelles permissions. BWF réutilise ce contrôleur pour produire la mise à jour.

## Pourquoi rejouer le GET ?

Avec des requêtes périodiques, chaque onglet interroge le serveur à intervalles fixes. Il faut arbitrer entre le nombre de requêtes à vide et le délai avant qu’une écriture devienne visible. Auto Refresh déclenche le travail à partir d’une écriture validée en base. Une tâche de fond ou une commande SQL peut donc faire évoluer une page ouverte sans connaître ses lecteurs.

Envoyer des événements métier au navigateur est une autre possibilité. Elle convient quand le client possède déjà les données et sait les présenter. Pour une vue HTML calculée sur le serveur, elle oblige à exprimer aussi côté client comment une modification affecte une liste filtrée, une pagination ou des boutons réservés à certains lecteurs. Rejouer le GET garde ces décisions dans le contrôleur. En échange, PostgreSQL collecte les écritures, le serveur conserve des abonnements et une seule écriture peut occasionner plusieurs rendus.

## Ce qui déclenche une mise à jour

1. **Au premier GET**, le contrôleur entoure les lectures et le rendu HTML avec `autoRefreshWith`. Il déclare les tables à surveiller avec `Gen.watch_lists`. Le serveur conserve le GET, cette liste et une empreinte du HTML pour ce lecteur.
2. **À l’ouverture de la WebSocket**, le navigateur présente l’identifiant d’abonnement et l’empreinte reçus dans le HTML. Si le premier rendu est encore à jour, BWF le reprend directement. Si une table déclarée a changé entre le rendu et le rattachement ou si l’écoute PostgreSQL a été interrompue, BWF refait le GET.
3. **Au commit**, PostgreSQL informe BWF des tables modifiées. Pour chaque abonnement concerné, BWF rassemble les changements en attente. Un lot peut comprendre plusieurs commits ou seulement une partie des notifications d’un commit.
4. **Au rejeu**, le GET repasse par le routeur et les contrôles d’accès avec les cookies de la connexion. Les lectures placées avant le bloc s’exécutent à nouveau. À l’entrée du bloc, le prédicat peut écarter un lot et économiser les requêtes de ce bloc. Une écriture sur une table absente de la déclaration ne déclenche même pas ce rejeu.
5. **À l’envoi**, BWF compare l’empreinte du HTML avec celle du rendu précédent. Si elles diffèrent, le client reçoit le HTML et met à jour la page ou le fragment. Les lignes PostgreSQL utilisées pour la décision restent sur le serveur.

Le contrôleur choisit où commence le suivi. Il peut ainsi suivre la représentation HTML d’une route qui sert également du JSON. L’URL, les paramètres et les représentations gardent leur définition OpenAPI ordinaire. Un GET suivi doit pouvoir s’exécuter plusieurs fois. Réservez les mutations aux actions d’écriture.

## Ce que le prédicat peut décider

Le premier argument de `Gen.watch_lists` décrit quelles écritures peuvent rendre la vue périmée. Une table peut être déclarée même si le GET ne la lit pas. Inversement, ajouter un SELECT ou une jointure ne modifie aucun abonnement. Si une nouvelle table doit réveiller la vue, ajoutez-la à la déclaration. Le prédicat affine cette décision pour **le lecteur concerné**. Il accepte un lot dès qu’une écriture peut modifier sa vue. Avec `Gen.watch_lists([Gen.table.Article{}], _ => True{})`, chaque lot pertinent entraîne la relecture du bloc. Un HTML identique économise l’envoi, mais les requêtes et le rendu ont déjà eu lieu. Un filtre précis est surtout intéressant quand des lecteurs consultent des sélections différentes d’une table souvent modifiée.

Le framework installe les triggers via `scripts/bwf migrate`, après les migrations de l’application. Sur une table ordinaire, le trigger conserve les lignes complètes dans `bwf_runtime.change_notifications`, dans la même transaction que l’écriture. Une insertion donne la nouvelle ligne, une suppression l’ancienne, une modification les deux. Un rollback annule aussi l’enregistrement. Au commit, `NOTIFY` transmet le nom de la table et une référence au contenu privé. Les triggers couvrent les tables applicatives même sans lecteur connecté. Le processus BWF charge les valeurs de ligne seulement si un abonnement actif a déclaré la table. Une écriture ultérieure peut purger les entrées de plus de 30 secondes. [Triggers installés par BWF](../scripts/refresh_triggers.sql)

### Quel type reçoit la fonction ?

`Gen.watch_lists(tables, should_refresh)` donne à la fonction **une liste de changements par table**, dans l’ordre de la déclaration. Avec les articles et les commentaires, le premier paramètre contient les opérations sur les articles, le second celles sur les commentaires. Si seuls des commentaires ont changé, la première liste vaut `[]`. Si les deux tables ont changé, le prédicat dispose des deux listes et prend une seule décision pour la vue.

Ce prédicat accepte toute écriture sur un article et seulement les insertions de commentaires.

```bend
def has_insert(comments: Gen.change_list(Gen.table.ArticleComment{})) -> Bool:
  match comments:
    case Nil{}: False{}
    case Refresh.Insert{_} <> _: True{}
    case _ <> rest: has_insert(rest)

def should_refresh(articles: Gen.change_list(Gen.table.Article{}),
                   comments: Gen.change_list(Gen.table.ArticleComment{})) -> Bool:
  match articles:
    case Nil{}: has_insert(comments)
    case _: True{}

def filter() -> Refresh.Filter:
  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{}], should_refresh)
```

Dans `comments`, un élément a le type `Refresh.Change<"article_comments", Gen.ArticleComment>`. On peut ouvrir directement `Refresh.Insert{new}`, `Refresh.Update{old, new}` ou `Refresh.Delete{old}`. Chaque ligne est un modèle complet généré depuis PostgreSQL. Par exemple, `Gen.ArticleComment.article_id(old)` lit la clé étrangère avant une modification. Bend vérifie le nombre de paramètres et leur type. Inverser les tables demande aussi d’inverser les paramètres correspondants.

Les listes conservent chacune l’ordre des opérations du lot reçu. Si une décision dépend de l’entrelacement entre plusieurs tables, `Gen.watch` fournit aussi le lot sous forme d’une seule liste de changements typés. [Génération des modèles et des signatures](../scripts/SqlMetadata/Models.bend)

Un filtre doit tenir compte des lignes qui entrent dans la sélection ou en sortent. Une réponse fausse à tort peut laisser un lecteur avec du HTML périmé. Quand BWF manque d’information pour appliquer le filtre, il recalcule le rendu. C’est notamment le cas pour une référence expirée sur une table déclarée, un décodage impossible, un lot dépassant 64 Kio ou une notification globale de table telle que `TRUNCATE`.

## Exemple du Journal — deux pages pour une seule modification

Supposons qu’un commentaire passe de l’article A à l’article B. Le commentaire doit disparaître de la liste de A et apparaître dans celle de B. Tester seulement le nouvel `article_id` mettrait B à jour et laisserait le commentaire affiché sur A.

Le contrôleur résout d’abord l’adresse de l’article. Dans la branche HTML, il entoure le chargement du détail avec ce bloc. [Contrôleur de l’article](../examples/canonical/routes/article/_slug/get.bend)

```bend
Live.autoRefreshWith(Gen.ArticleResponse<Accept.Html{}>,
  article_filter(address, id), Gen.ArticleUnchanged{},
  load_view(viewer, Accept.Html{}, address, None{}))
```

Le type `Gen.ArticleResponse<Accept.Html{}>` décrit la réponse de cette branche. Le prédicat `article_filter` décide si BWF doit exécuter `load_view`. Si le lot est écarté, le contrôleur renvoie la réponse typée `Gen.ArticleUnchanged{}` et l’onglet garde son HTML.

Voici les cinq tables que la fiche article déclare. Le prédicat compare les articles à l’adresse ouverte et les commentaires à leur article parent. Pour les favoris, les utilisateurs et les relations de suivi, il accepte toute écriture. Une table absente de cette liste ne déclenche aucun rejeu de ce GET.

```bend
def article_filter(slug: Gen.ArticleSlug, article: Gen.ArticleId) -> Refresh.Filter:
  Gen.ArticleSlug{address, _} = slug
  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{}, Gen.table.ArticleFavorite{}, Gen.table.User{}, Gen.table.Follow{}],
    should_refresh(address, article))
```

Le contrôleur a déjà résolu l’adresse et l’identifiant de l’article. Il les passe à `should_refresh(address, article)`. BWF fournit ensuite les cinq listes au prédicat. Quand les trois dernières sont vides, seules les lignes de cet article et de ses commentaires peuvent justifier une relecture.

```bend
def should_refresh(address: String, article: Gen.ArticleId,
                   articles: Gen.change_list(Gen.table.Article{}), comments: Gen.change_list(Gen.table.ArticleComment{}),
                   favorites: Gen.change_list(Gen.table.ArticleFavorite{}), users: Gen.change_list(Gen.table.User{}),
                   follows: Gen.change_list(Gen.table.Follow{})) -> Bool:
  match favorites users follows:
    case Nil{} Nil{} Nil{}:
      Gen.any_change(~Gen.table.Article{}, ~String, ~(key => row => matches_address(key, Gen.Article.slug(row))), address, articles) ||
        Gen.any_change(~Gen.table.ArticleComment{}, ~Gen.ArticleId, ~comment_matches, article, comments)
    case _ _ _: True{}
```

Sur une mise à jour, `Gen.any_change` teste les deux versions de la ligne. Pour le commentaire déplacé, la page de A correspond à l’ancienne valeur et la page de B à la nouvelle. Les deux relisent leurs données. Pour un article C sans rapport, le prédicat écarte ce changement avant le chargement du détail. Le même principe couvre le changement de slug d’un article consulté à son ancienne adresse.

Sur [l’accueil](../examples/canonical/routes/get.bend), seul le flux « Following » d’un lecteur connecté surveille `follows`. Un changement de suivi doit concerner ce lecteur. Pour un flux filtré par tag, le filtre vérifie l’ancienne et la nouvelle liste de tags de l’article. La page complète recalcule aussi les tags populaires quand les tags d’un autre article changent. La [pagination](../examples/canonical/routes/feed/get.bend) charge uniquement la liste d’articles avec `GET /feed`. Elle garde l’URL de l’accueil dans l’historique.

Sur [le profil](../examples/canonical/routes/profile/_username/get.bend), la première requête lit l’identifiant du profil avec les informations de l’en-tête. Si Bob publie, le filtre des publications d’Alice évite la requête qui charge ses articles. Si un article change d’auteur, les deux profils sont concernés, quelle que soit la page de résultats affichée. Seul un suivi entre le lecteur et le profil affiché peut modifier le bouton de l’en-tête.

Un article entre dans les favoris d’Alice par une écriture sur `article_favorites`. Une publication seule ne suffit donc pas à rafraîchir cet onglet. La modification ou la suppression d’un article de n’importe quel auteur peut en revanche toucher un favori. Les deux onglets et l’accueil tiennent compte des favoris des autres lecteurs, car chaque carte affiche un compteur.

## Activation dans une application

1. Exécutez `scripts/bwf migrate` pour installer les triggers dans les schémas de l’application.
2. Démarrez le serveur avec `Server.serve_with_refresh` et chargez `AutoRefresh.assets()` dans le layout.
3. Dans le contrôleur, entourez le calcul que vous voulez pouvoir rejouer avec `autoRefreshWith`. Fournissez le type de réponse, la déclaration `Gen.watch_lists(tables, prédicat)`, la réponse en cas de lot écarté et le calcul du rendu. Pour une action qui renvoie directement `Controller.Response`, utilisez `Controller.unchanged()` comme réponse de repli.

## Pages et fragments HTMX

Le premier GET d’une page couvre son contenu inclus. Pour obtenir une région autonome, faites passer son GET HTMX par le bloc suivi et renvoyez le HTML de la région. BWF omet le layout pour cette requête ciblée. Une racine unique avec un identifiant stable reçoit le marqueur pour le remplacement extérieur. Pour un contenu sans cette racine, BWF place un marqueur au début des enfants de la cible. La pagination peut ainsi rendre et abonner sa nouvelle liste en un seul GET. L’onglet multiplexe ces abonnements sur une WebSocket et retire ceux dont la cible disparaît. Morphdom conserve les champs en cours d’édition.

Pour conserver un formulaire chargé séparément par HTMX, placez `hx-preserve` sur son conteneur et donnez-lui un `id` stable. Lors du rafraîchissement du parent, Auto Refresh conserve le contenu si le nouveau rendu demande sa conservation avec le même identifiant. Dans [Journal](../examples/canonical/routes/article/_slug/get.bend), cet identifiant inclut le slug de l’article. Un nouveau commentaire met ainsi la liste à jour sans recharger le formulaire ni perdre le brouillon.

Les abonnements sont locaux au processus. Derrière plusieurs instances, dirigez le GET et la WebSocket du lecteur vers le même processus.

La WebSocket conserve les cookies reçus à son ouverture. Quand une navigation HTMX retire le dernier abonnement, le navigateur ferme la connexion. Il en ouvre une nouvelle avec les cookies à jour dès qu’une page en a besoin.

Si un abonnement expire, le navigateur recharge la page par un seul GET HTMX avant de se reconnecter. Il demande alors un rendu de confirmation par WebSocket. Si le contenu est identique, la page reste intacte. Si le serveur refuse à nouveau l’abonnement avant de le confirmer, même pour un autre motif, le navigateur suspend cet abonnement et émet `bwf:refresh-error`.

## Déploiement et vérification

Derrière un reverse proxy HTTPS, définissez `BWF_PUBLIC_ORIGIN` à l’origine publique exacte, par exemple `https://journal.example.org`. Transmettez l’upgrade WebSocket sur `/_bwf/live` et autorisez les connexions longues. En développement HTTP direct, le serveur vérifie l’origine du navigateur par rapport à l’en-tête Host. Un processus partage une connexion PostgreSQL LISTEN et accepte jusqu’à 256 connexions actives, avec au plus 256 abonnements par connexion.

Si le serveur et les migrations utilisent des rôles différents, accordez `USAGE` sur `bwf_runtime` et `SELECT` sur `bwf_runtime.change_notifications` au rôle serveur de confiance qui peut lire les lignes complètes de l’application. Sans cet accès, BWF rafraîchit les vues concernées à partir du nom de la table.

Dans l’onglet Réseau du navigateur, choisissez le filtre WS et ouvrez un article. L’ouverture reçoit le statut 101. Publiez un commentaire depuis une autre fenêtre et inspectez les messages de la connexion pour lire le HTML reçu. Un onglet qui consulte le flux d’articles conserve son abonnement et sa pagination.

`scripts/bwf test` vérifie les tables déclarées, les tables lues mais absentes de la déclaration, les transactions annulées, le filtrage des changements, les deux modes de fragment et le rattrapage après reconnexion. Pour le test navigateur, démarrez le Journal sur une base de test, ouvrez-le avec Playwright CLI, puis lancez `playwright-cli run-code --filename=tests/auto_refresh_browser.js`. Le scénario crée deux utilisateurs et onze articles. [Capture des lignes et référence dans le fork IHP](https://github.com/vcombey/ihp/blob/5828be12b5ed57286531f9dce281004e4538c403/ihp/IHP/AutoRefresh.hs#L487)

Sur le Journal, `playwright-cli run-code --filename=tests/auto_refresh_session_browser.js` vérifie le nombre de GET après une visite du formulaire d’inscription, un changement de cookie et un refus persistant.

Sur la fixture native `tests/LiveViews.bend`, `playwright-cli run-code --filename=tests/live_subscriptions_browser.js` vérifie les messages d’abonnement pendant un échange HTMX et une reconnexion.
