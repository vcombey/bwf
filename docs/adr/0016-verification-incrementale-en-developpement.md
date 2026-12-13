---
status: accepted
---

# Vérifier chaque version avant de la servir en développement

Sous Bun, `bwf dev` conserve la dernière version valide pendant la compilation. Servir immédiatement les modifications puis les vérifier en arrière-plan permettrait de répondre plus tôt, au risque d’exécuter une action que Bend ou TypedSQL rejette ensuite.

Pour accélérer le rechargement, chaque session de développement pourra réutiliser les résultats de vérification dont les dépendances restent valides. En cas de doute, Bwf refera les vérifications concernées avant de servir la nouvelle version. À sources identiques, la compilation incrémentale devra accepter et rejeter les mêmes programmes qu’une compilation complète, signaler les mêmes erreurs et produire le même comportement HTTP.

Une signature Bend inchangée ne suffit pas si la vérification d’un appelant a utilisé le corps de la fonction. De même, une requête SQL inchangée peut devenir invalide quand le contrat OpenAPI modifie le record projeté, comme dans l’[ADR 0005](0005-projections-sql-imbriquees.md).

## Sauvegardes successives

Si une nouvelle sauvegarde arrive pendant la compilation, Bwf pourra abandonner le travail devenu inutile. Seule la dernière sauvegarde encore d’actualité pourra remplacer la version servie. Si elle échoue, Bwf affichera son diagnostic et conservera la dernière version déjà en service.

Les tests compareront les résultats incrémentaux à ceux d’une compilation complète sur des séquences de modifications, d’erreurs et de corrections, y compris après un renommage, une suppression ou un retour à une version antérieure.
