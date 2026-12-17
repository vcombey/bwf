---
status: accepted
---

# Partager les identifiants et les valeurs métier entre HTTP et PostgreSQL

## Objectif retenu

Une action doit pouvoir passer un identifiant de commentaire reçu par HTTP à TypedSQL et construire une URL depuis le résultat d’une lecture sans conversion manuelle. Le compilateur doit refuser un numéro de page aux deux endroits. La conversion générale vers `String` est hors périmètre.

## Références aux schémas générés depuis PostgreSQL

Bwf génère `Gen/Db.openapi.yaml` depuis la base migrée. L’application choisit les schémas à réutiliser par une référence OpenAPI standard. Pour chaque [colonne liée](../../GLOSSARY.md#colonne-liée) au sens de l’[ADR 0023](0023-typage-des-cles-et-des-colonnes-liees.md), Bwf conserve l’identité du [type partagé](../../GLOSSARY.md#type-partagé) lors de la résolution de la référence.

```yaml
components:
  schemas:
    UserId:
      $ref: './Gen/Db.openapi.yaml#/components/schemas/UserId'
    CommentId:
      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleCommentId'
      minimum: 1
    ArticleSlug:
      $ref: './Gen/Db.openapi.yaml#/components/schemas/ArticleSlug'
      minLength: 1
      not:
        type: string
        enum: [., ..]
```

Les paramètres et les réponses peuvent ensuite utiliser `$ref: '#/components/schemas/CommentId'`. Les contraintes supplémentaires s’appliquent conjointement à celles du schéma référencé. Bwf vérifie les références et les contraintes à la compilation, puis produit un document public autonome qui ne dépend pas du fichier généré localement.

Dans Journal, `integer` donne les bornes d’un entier signé de 32 bits. Le minimum de 1 vient du contrat. De même, la colonne texte du slug ne suffit pas à exclure les segments de chemin `.` et `..`. Une contrainte de saisie plus stricte peut rester propre à une opération. Par exemple, la limite de 64 caractères à la modification du nom de compte n’empêche pas de lire un profil existant dont le nom est plus long.

## Code applicatif

Dans Journal, la ligne d’article contient une clé étrangère vers son auteur. La réponse HTTP contient un auteur imbriqué et l’état du favori pour le lecteur. Les deux structures peuvent partager le type du slug. La [projection SQL](0005-projections-sql-imbriquees.md) construit directement la réponse attendue.

L’[ADR 0025](0025-espace-de-noms-commun-gen.md) fixe la règle de nommage dans `Gen`. Le Journal réserve `Gen.Article` à la table et nomme le composant HTTP `ArticleDetails`. Le schéma public `CommentId` réutilise directement `Gen.ArticleCommentId` dans les signatures Bend.

TypedSQL utilise l’origine des colonnes indiquée par PostgreSQL. Une expression comme `42 AS id` ne prouve aucune identité. L’alias SQL seul ne suffit donc pas à produire un `Gen.ArticleCommentId`. La requête vérifie toujours l’existence du commentaire et les droits de son auteur.

## Contraintes et limites

Une référence directe au catalogue définit les contraintes communes aux entrées HTTP et aux lectures SQL. Pour restreindre uniquement une saisie, le Journal définit `AccountUsername` avec une référence locale à `Username` et `maxLength: 64`. TypedSQL accepte cette valeur pour écrire dans `users.username`. Une lecture renvoie toujours le type commun `Gen.Username`.

Le catalogue prend en charge les entiers signés de PostgreSQL, les chaînes de caractères, les booléens et les UUID. Une clé composée ne crée pas de type unique pour le tuple. Les références à des colonnes absentes ou non prises en charge échouent à la compilation.

Une migration qui élargit un entier peut modifier les bornes du contrat public. Il faut relire le contrat généré lors de cette migration. Si une contrainte commune se renforce, Bwf vérifie les valeurs à la lecture. La compilation sur la base de construction ne contrôle pas les données existantes en production.
