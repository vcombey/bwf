# BWF — Bend Web Framework

BWF est un projet de framework web pour Bend 2 inspiré d’IWF et d’IHP.
Le périmètre initial tient en trois briques : SQL PostgreSQL vérifié au build,
HTML généré et vérifié par Bend, et vues rafraîchies via HTMX quand la base change.

[Étude de faisabilité initiale](docs/faisabilite.md)

## Prototype PostgreSQL → Bend → HTML

Le prototype dans `examples/notes` reprend les deux passes de
[IWF](https://github.com/vcombey/iwf). PostgreSQL décrit une requête statique,
puis le préprocesseur produit ses types Bend et une fonction de rendu à partir
d'un fragment `.bwf.html`. Le binaire interroge PostgreSQL via libpq et imprime
le HTML généré.

Préparer une base de développement **vide** dans `DATABASE_URL`. Prérequis
locaux : Bend 2.0.40, `uv`, un compilateur C et les outils et en-têtes libpq.

```sh
psql -X -v ON_ERROR_STOP=1 "$DATABASE_URL" -f examples/notes/schema.sql
psql -X -v ON_ERROR_STOP=1 "$DATABASE_URL" -f examples/notes/refresh.sql
uv run --no-project --with psycopg tools/generate.py examples/notes
bend examples/notes/main.bend -o /tmp/bwf-note.c
cc -O2 /tmp/bwf-note.c -I"$(pg_config --includedir)" -lpq -lm -pthread -o /tmp/bwf-note
/tmp/bwf-note
```

Le générateur demande à PostgreSQL de préparer et décrire le SQL sans
l'exécuter. Il transforme les OID des paramètres et des colonnes en types Bend,
avec des colonnes enveloppées dans `Maybe`. Cela couvre aussi le `NULL` produit
par une expression ou une jointure. La garantie porte sur la requête face au
schéma utilisé au build et sur les types Bend à la frontière. La disponibilité
de la base, les contraintes lors d'une écriture et la dérive du schéma
restent des conditions d'exécution.

Le prototype couvre une requête paramétrée et un fragment à interpolations
texte échappées. Le pont libpq connaît les deux colonnes de la démo. Les templates
`~` de Bend spécialisent de la syntaxe Bend déjà parsée. Le préprocesseur
`.bwf.html` fournit donc la syntaxe HTML pour cette première version.
[Guide Bend](https://github.com/bendlang/bend/blob/main/guide/GUIDE.md)

### Auto-refresh

Le trigger de la démo publie `public.notes` sur le canal PostgreSQL
`bwf_refresh` lors d'une écriture commitée, y compris depuis un autre client.
La prochaine tranche est un listener PostgreSQL par processus qui diffuse les
invalidations en SSE. Chaque vue déclare les tables dont elle dépend. HTMX
redemande un fragment GET et le serveur relit alors la base. À la connexion
ou à la reconnexion SSE, une invalidation initiale permet de rattraper les
changements survenus sans listener. Le flux transporte un signal de
rafraîchissement, et le GET reconstruit la vue avec les permissions courantes.
[Extension SSE de HTMX](https://htmx.org/extensions/sse/) ·
[PostgreSQL NOTIFY](https://www.postgresql.org/docs/current/sql-notify.html)
