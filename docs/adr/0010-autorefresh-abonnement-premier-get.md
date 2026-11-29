# Créer l’abonnement Auto Refresh au premier GET

Le serveur crée l’abonnement de rendu pendant le premier GET et expose son identifiant dans le HTML de la réponse. La WebSocket rattache le navigateur à cet abonnement et réutilise les dépendances du premier rendu si celui-ci est encore à jour.

Une écriture pertinente entre les lectures du premier rendu et le rattachement doit être rattrapée. Si le serveur ne peut pas établir que le premier rendu est encore à jour, il relance le rendu. Cette distinction permet à un premier GET sans changement d’être suivi par la WebSocket au prix d’un seul rendu.
