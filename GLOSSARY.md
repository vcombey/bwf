# Bwf

Bwf est un framework web pour Bend. Le routage relie les requêtes HTTP aux actions de l’application.

## Routage

### Route

Une méthode HTTP et un motif de chemin nommés, avec les valeurs attendues dans les segments variables du chemin.

### Liaison de route

L’association d’une **route** à l’action qui la traite et aux conditions d’accès à cette action.

## Vues

### Réponse fragment

Une réponse HTML qui contient la partie d’une page qu’une interaction met à jour. La page complète et la réponse fragment peuvent partager la même **route**.
