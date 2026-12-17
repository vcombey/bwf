---
status: accepted
---

# Typer les clés et les colonnes explicitement liées au contrat

Un numéro de page et un [identifiant de commentaire](../../GLOSSARY.md#identifiant-de-ressource) peuvent tous deux être des entiers. TypedSQL les distingue quand une requête vise la clé d’un commentaire.

Dans `Gen/Types.bend`, Bwf déduit le type des clés primaires simples et des clés étrangères simples validées à partir du schéma PostgreSQL. Une clé étrangère compatible partage le type de la clé qu’elle référence. Pour les autres colonnes, comme le slug d’un article, l’application peut déclarer un lien explicite avec un type du contrat OpenAPI.

Donner un type distinct à chaque colonne imposerait des conversions pour des opérations courantes, comme initialiser une description avec un titre. Les colonnes ordinaires sans lien explicite conservent leur type SQL usuel.
