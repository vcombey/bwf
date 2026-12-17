---
status: accepted
---

# Donner un type à chaque colonne PostgreSQL

Un numéro de page et un [identifiant de commentaire](../../GLOSSARY.md#identifiant-de-ressource) peuvent tous deux être des entiers. TypedSQL les distingue quand une requête vise la clé d’un commentaire.

Dans `Gen/Types.bend`, Bwf déduit le type de chaque colonne du schéma PostgreSQL migré. Une clé étrangère simple, validée et compatible partage le type de la colonne qu’elle référence. Les autres colonnes ont chacune leur propre type, même quand aucune opération HTTP ne les expose.

Par exemple, `articles.title` et `articles.body` contiennent du texte. La ligne `Gen.Article` expose respectivement `Gen.ArticleTitle` et `Gen.ArticleBody`. Une écriture dans `title` refuse un corps d’article ou une chaîne brute. Initialiser un titre à partir de texte demande une conversion explicite, par exemple `Gen.make_ArticleTitle(text)`. Un champ de saisie plus contraint comme `Gen.ArticleFormTitle` peut être écrit directement dans sa colonne.

La nullabilité reste visible avec `Maybe`. Pour les tableaux PostgreSQL, le type de colonne s’applique à chaque élément. Ainsi, `articles.tags` donne `List<&2, Maybe<&2, Gen.ArticleTags>>`. Les dates de création et de modification sont respectivement de type `Gen.ArticleCreatedAt` et `Gen.ArticleUpdatedAt`.

Le contrat OpenAPI choisit les types à partager par référence au catalogue généré, selon l’[ADR 0024](0024-types-partages-entre-openapi-et-postgresql.md). L’ajout d’une colonne dans la base ne l’expose pas dans l’API publique.
