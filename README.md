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

Exporter `DATABASE_URL` avec l’URL d’une base de développement **vide**.
Le prototype demande Bend 2.0.40, `uv`, un compilateur C et les outils et
en-têtes libpq.

```sh
psql -X -v ON_ERROR_STOP=1 "$DATABASE_URL" -f examples/notes/schema.sql
psql -X -v ON_ERROR_STOP=1 "$DATABASE_URL" -f examples/notes/refresh.sql
uv run --no-project --with psycopg==3.3.9 tools/generate.py examples/notes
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

## Auto-refresh dans le navigateur

Avec la même `DATABASE_URL`, lancer le serveur de la démo puis ouvrir
`http://127.0.0.1:8080`. La page charge HTMX et son extension SSE depuis jsDelivr,
avec versions et sommes d’intégrité fixées.

```sh
uv run --no-project --with psycopg==3.3.9 examples/notes/serve.py /tmp/bwf-note
```

Dans un autre terminal, avec la même variable exportée, modifier la note dans
PostgreSQL. Le texte change dans les onglets ouverts.

```sh
psql -X "$DATABASE_URL" -c "UPDATE public.notes SET body = 'Écrit depuis psql' WHERE heading = 'BWF'"
```

Le trigger de la démo publie `public.notes` sur le canal PostgreSQL
`bwf_refresh` après le commit. La vue déclare sa dépendance dans
`NOTES_TABLES`. Un listener PostgreSQL par processus diffuse les invalidations
aux onglets connectés à `/events/notes`. Chaque événement demande à HTMX de
recharger `/fragments/notes`. Ce GET lance le binaire Bend, qui relit PostgreSQL
et rend le fragment typé. Le flux SSE transporte uniquement le signal de
rafraîchissement.

Une nouvelle connexion SSE ou une reconnexion du listener PostgreSQL
déclenche aussi un rafraîchissement pour rattraper les écritures intervenues
pendant la coupure. Python sert la page et le flux SSE. Le rendu et la requête
applicative restent dans le binaire Bend, lancé une fois par GET dans cette
démo locale.
[Extension SSE de HTMX](https://htmx.org/extensions/sse/) ·
[PostgreSQL NOTIFY](https://www.postgresql.org/docs/current/sql-notify.html)
