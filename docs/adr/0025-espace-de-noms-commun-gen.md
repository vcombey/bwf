---
status: accepted
---

# Résoudre les conflits de noms dans le contrat OpenAPI

Les types issus de PostgreSQL et du contrat OpenAPI partagent un seul espace de noms `Gen`. Une référence `$ref` au même [type partagé](../../GLOSSARY.md#type-partagé) réutilise sa déclaration. Deux définitions indépendantes qui produisent le même nom Bend bloquent la compilation, même si leurs champs sont identiques.

Bwf indique le nom en conflit et les deux origines. En cas de conflit avec une table, le développeur doit renommer le composant OpenAPI et mettre à jour ses références. Bwf ne crée ni suffixe automatique ni alias local pour contourner le conflit.

Dans Journal, la table `articles` conserve `Gen.Article`. Le développeur peut nommer la réponse HTTP `ArticleDetails` pour obtenir `Gen.ArticleDetails`. Ce choix reste visible dans le contrat public et peut nécessiter une adaptation des clients générés, même si le JSON échangé reste identique.
