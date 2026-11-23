# BWF — Bend Web Framework

BWF est un framework pour Bend 2 inspiré d’[IWF](https://github.com/vcombey/iwf)
et d’IHP. PostgreSQL vérifie le SQL au build, Bend vérifie les paramètres et
les résultats des requêtes ainsi que les appels aux vues, et HTMX met à jour
les fragments lorsque leurs tables changent.

Le paquet [bwf/](bwf/) contient la CLI, les générateurs, le pont libpq et
le serveur HTTP/SSE. [examples/notes/](examples/notes/) est une
application qui utilise ces interfaces via son fichier
[bwf.toml](examples/notes/bwf.toml).

## Lancer la démo

Prérequis locaux : Python 3.11 ou supérieur, `uv`, Bend 2.0.40, un compilateur
C et les outils et en-têtes libpq. Exporter `DATABASE_URL` vers une base
PostgreSQL 14 ou supérieure, vide pour la démo.

```sh
psql -X -v ON_ERROR_STOP=1 "$DATABASE_URL" -f examples/notes/schema.sql
uv run bwf build examples/notes
uv run bwf refresh-install examples/notes
uv run bwf serve examples/notes
```

Ouvrir `http://127.0.0.1:8080`, puis modifier la note avec la même
`DATABASE_URL` dans un autre terminal. Le fragment se met à jour dans les
onglets ouverts.

```sh
psql -X "$DATABASE_URL" -c "UPDATE public.notes SET body = 'Écrit depuis psql' WHERE heading = 'BWF'"
```

## Créer une application

Créer un dossier avec un fichier `bwf.toml`. Par exemple :

```toml
[queries]
products = "products.sql"

[views.product]
source = "product.bwf.html"
args = ["label"]

[pages]
"/" = "index.html"

[routes.catalog]
path = "/fragments/catalog"
source = "catalog.bend"
events = "/events/catalog"
tables = ["public.products"]
```

1. Appliquer le schéma à la base de référence. Écrire le SQL avec des
   paramètres PostgreSQL `$1`, `$2`, etc. BWF demande à PostgreSQL de préparer
   et décrire chaque requête du manifeste, puis génère
   `generated/query_<nom>.bend`. Ce module expose `Params`, `Row` et
   `run(Params) -> IO(List<&2, Row>)`. Les colonnes sont dans `Maybe`, même
   si une colonne d’origine est déclarée `NOT NULL`, car une expression ou
   une jointure peut produire `NULL`.
2. Écrire les fragments `.bwf.html` avec des interpolations texte comme
   `{label}`. Le générateur produit une fonction `render` dans
   `generated/view_<nom>.bend`. Bend vérifie les arguments de cette fonction
   et son résultat est le type `Html` partagé par les vues. Le rendu échappe
   le texte interpolé. Un handler Bend lit PostgreSQL avec le module de
   requête, transforme les données et rend le fragment avec
   `Html.print_html`. Voir le [handler de la démo](examples/notes/main.bend).
3. Pour une route live, déclarer son URL SSE et ses tables. `bwf refresh-install`
   installe les triggers PostgreSQL déclarés et peut être relancé. La commande
   s’exécute avec un rôle autorisé à créer la fonction dans `public` et à
   installer des triggers sur les tables. Dans la page, relier la route et
   le flux avec les attributs HTMX de [l’exemple](examples/notes/index.html).
   Le serveur envoie une invalidation après commit et après une reconnexion.
   HTMX recharge le fragment GET, qui relit alors la base.

Depuis le dépôt BWF, toute application peut se construire et se lancer avec
`uv run bwf build /chemin/vers/app` et `uv run bwf serve /chemin/vers/app`.
Le paquet s’installe aussi avec `uv tool install /chemin/vers/bwf`. La CLI
utilise le dossier courant si le chemin de l’application est omis.
`BEND` et `CC` permettent d’indiquer les exécutables de compilation.

Le prototype prend en charge les requêtes qui renvoient des lignes, avec
les types PostgreSQL `bool`, `text` et `varchar`. Le contrat SQL se réfère
au schéma utilisé au build. Le pont libpq vérifie aussi les colonnes à
l’exécution. Le serveur de développement écoute sur localhost et lance un
binaire Bend par GET. Le langage de vues couvre un sous-ensemble HTML avec
attributs statiques et interpolations texte.

Le test de découplage construit une application dans un dossier temporaire.
Il utilise une base PostgreSQL via `BWF_TEST_DATABASE_URL` et exécute des
requêtes de test en lecture seule.

```sh
uv run python -m unittest discover -s tests -v
```

[Étude de faisabilité initiale](docs/faisabilite.md) ·
[Extension SSE de HTMX](https://htmx.org/extensions/sse/)
