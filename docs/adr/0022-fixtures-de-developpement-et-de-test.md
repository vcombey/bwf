---
status: accepted
---

# Séparer les fixtures des migrations

Les développeurs doivent pouvoir modifier les données d’exemple sans changer l’historique des migrations ni introduire ces données en production. Chaque application pourra conserver ses [fixtures](../../GLOSSARY.md#fixtures) dans un fichier PostgreSQL facultatif, `Fixtures.sql`, à sa racine. Les migrations resteront la source du schéma.

À la création de la base de développement, `bwf dev` appliquera les migrations puis chargera les fixtures. Les démarrages suivants conserveront les données locales. Si le développeur modifie le fichier, Bwf lui indiquera comment réinitialiser la base. Le rechargement à chaud ne rejouera aucune insertion. Les auteurs des fixtures pourront ainsi écrire de simples `INSERT`.

`bwf db reset` recréera la base locale à partir des migrations et des fixtures. Avec `--no-fixtures`, la commande s’arrêtera après les migrations. `bwf db console` ouvrira une session PostgreSQL locale. `bwf db dump` exportera les données de l’application dans `Fixtures.sql`, en excluant les sessions, l’historique des migrations et les données internes de Bwf.

`bwf test` chargera les fixtures après les migrations dans une base de test isolée. Les bases de compilation de `bwf check` et `bwf build` ne recevront que les migrations. `bwf migrate` ignorera toujours les fixtures.

`bwf new` fournira un exemple commenté dans `Fixtures.sql`. Le projet initial continuera de démarrer sans PostgreSQL, conformément à l’[ADR 0021](0021-version-de-bwf-par-projet.md). Journal illustrera le résultat avec cinq profils, une vingtaine d’articles Markdown, des tags, des commentaires, des favoris et des abonnements. Les UUID seront déterministes et un compte de démonstration permettra d’essayer les parcours connectés.
