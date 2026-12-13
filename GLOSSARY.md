# Bwf

Bwf est un framework web pour Bend. Le routage relie les requêtes HTTP aux actions de l’application.

## Routage

### Route

Une méthode HTTP et un motif de chemin nommés, avec les valeurs attendues dans les segments variables du chemin.

### Liaison de route

L’association d’une **route** à l’action qui la traite et aux conditions d’accès à cette action.

### Contrat OpenAPI

Le document qui décrit un ensemble de **routes** d’une application Bwf et précise leurs paramètres, leurs corps de requête et leurs réponses HTTP.

### Opération exposée en MCP

Une opération du **contrat OpenAPI** que l’application choisit de rendre appelable comme outil MCP. L’outil et la **route** donnent accès à la même action de l’application.

### Réponse négociée

La réponse d’une **route** dont le **contrat OpenAPI** propose plusieurs représentations pour un même statut. La requête indique laquelle le client préfère recevoir.

### Réponse d’erreur du framework

Une réponse HTTP que Bwf construit pour un échec de routage ou un incident interne qu’il traite.

## Vues

### Layout persistant

La partie commune de la page qui reste en place pendant une navigation interne, par exemple le menu et les zones globales de l’application.

### Réponse fragment

Une réponse HTML qui contient la partie d’une page qu’une interaction met à jour. La page complète et la réponse fragment peuvent partager la même **route**.

### Alerte de formulaire

Un message d’erreur affiché dans le formulaire dont l’envoi a échoué.

### Erreur de champ

Une erreur de validation rattachée à un champ précis d’un formulaire décrit par le **contrat OpenAPI**.

### Région autonome

Une zone de la page dotée d’une identité propre et pouvant recevoir une **réponse fragment**.

### Rendu suivi

La production d’une page ou d’une **réponse fragment** dont le contrôleur déclare les tables et le prédicat qui déterminent quand la remettre à jour.

### Abonnement de rendu

L’association entre une page ou une **région autonome** affichée par un lecteur et le **rendu suivi** dont elle reçoit les mises à jour.

### Lot de changements

Les écritures validées que Bwf a regroupées pour une décision de rafraîchissement d’un **abonnement de rendu**. Chaque modification de ligne conserve la table concernée et les versions disponibles avant et après l’écriture.

### Redirection douce

Une navigation vers une autre **route** qui conserve le **layout persistant**.

### Redirection complète

Une navigation vers une autre **route** qui reconstruit le **layout persistant** et le contexte de la page.

## Traductions

### Catalogue de messages

L’ensemble des messages d’interface disponibles dans les locales d’une application.

### Locale de référence

La locale qui définit les messages et les paramètres attendus dans le **catalogue de messages**.

## Journalisation

### Identifiant de requête

Une valeur qui permet de retrouver les événements produits pendant le traitement d’une même requête HTTP, même si plusieurs requêtes sont en cours.

## Développement

### Version servie

La version de l’application qui répond aux nouvelles requêtes HTTP. Si une sauvegarde introduit une erreur de compilation, la dernière version valide reste en service.

### Rechargement à chaud

La prise en compte d’une sauvegarde dans une session de développement qui a déjà servi une première version de l’application. La session reste ouverte même si le serveur redémarre.

### Délai de rechargement en développement

Le temps entre la sauvegarde d’une modification et la réception de la première réponse HTTP de la **version servie** qui reflète cette modification.

### Délai de diagnostic en développement

Le temps entre la sauvegarde d’une modification invalide et l’affichage de la première erreur de compilation qui se rapporte à cette sauvegarde.

### Durée de vérification des types

Le temps que Bend consacre à vérifier les déclarations de l’application et de ses dépendances pour une sauvegarde donnée. Cette durée exclut le chargement des sources, leur analyse syntaxique, la gestion du cache et la génération du programme.
