# Bwf

Bwf est un framework web pour Bend. Le routage relie les requêtes HTTP aux actions de l’application.

## Routage

### Route

Une méthode HTTP et un motif de chemin nommés, avec les valeurs attendues dans les segments variables du chemin.

### Liaison de route

L’association d’une **route** à l’action qui la traite et aux conditions d’accès à cette action.

### Contrat OpenAPI

Le document qui décrit un ensemble de **routes** d’une application Bwf et précise leurs paramètres, leurs corps de requête et leurs réponses HTTP.

### Identifiant de ressource

Une valeur qui désigne une ressource d’une catégorie précise dans le **contrat OpenAPI**, par exemple un numéro de commentaire ou un slug d’article. Un identifiant peut être une **valeur validée** même si la ressource n’existe plus ou si le demandeur ne peut pas y accéder.

### Opération exposée en MCP

Une opération du **contrat OpenAPI** que l’application choisit de rendre appelable comme outil MCP. L’outil et la **route** donnent accès à la même action de l’application.

### Réponse négociée

La réponse d’une **route** dont le **contrat OpenAPI** propose plusieurs représentations pour un même statut. La requête indique laquelle le client préfère recevoir.

### Réponse d’erreur du framework

Une réponse HTTP que Bwf construit pour un échec de routage ou un incident interne qu’il traite.

## Vues

### Layout

Le cadre commun à plusieurs pages. Un **layout** peut en contenir un autre, par exemple lorsque la navigation de l’administration apparaît à l’intérieur du cadre général du site.

### Layout racine

Le **layout** qui définit le document complet d’une page. Deux sections d’un même site peuvent avoir des layouts racines distincts.

### Layout persistant

Un **layout** qui reste en place pendant une navigation interne, par exemple le menu et les zones globales de l’application.

### Page d’erreur

La représentation HTML d’une erreur. Une même page peut présenter une **réponse d’erreur du framework** ou une erreur signalée par une action.

### Réponse fragment

Une réponse HTML qui contient la partie d’une page qu’une interaction met à jour. La page complète et la réponse fragment peuvent partager la même **route**.

### Alerte de formulaire

Un message d’erreur affiché dans le formulaire dont l’envoi a échoué.

### Contrainte de champ

Une condition du **contrat OpenAPI** que doit respecter la valeur d’un champ, par exemple la longueur minimale d’un mot de passe. Elle s’applique aussi bien aux données d’un formulaire qu’à un corps JSON décrits par le même schéma.

### Valeur validée

Une valeur dont le type garantit qu’elle respecte les **contraintes de champ** qui lui sont associées. Cette garantie porte sur la valeur exacte qui a été vérifiée.

### Type partagé

Le type commun à une colonne et aux champs du **contrat OpenAPI** qui désignent la même donnée. Il porte les règles communes à ces usages. Une opération peut imposer des **contraintes de champ** supplémentaires.

### Colonne liée

Une colonne de la base explicitement associée à un schéma du **contrat OpenAPI** pour partager le même type. Plusieurs champs du contrat peuvent désigner la même **colonne liée**, comme le numéro d’un commentaire dans son URL et dans sa représentation JSON.

### Erreur de champ

Une erreur de validation rattachée à un champ précis du **contrat OpenAPI**. Elle indique une **contrainte de champ** non satisfaite ou une **erreur métier**.

### Erreur métier

Un refus lié à une règle de l’application qui complète les **contraintes de champ**, par exemple un nom d’utilisateur déjà pris.

### Code d’erreur de champ

L’identifiant stable d’une **erreur de champ**. Un client peut reconnaître la même erreur quelle que soit la langue du message qui l’accompagne.

### État de formulaire

Les valeurs saisies qu’un formulaire peut réafficher et le résultat de la vérification de chaque champ. Un champ encore non vérifié se distingue d’un champ valide ou refusé. Un secret ne fait jamais partie des valeurs réaffichées.

### Demande de validation

Une demande de vérification des données sans exécution de l’action, même si tous les champs sont valides. Une **validation en cours de saisie** et une vérification demandée par un client JSON en sont deux exemples.

### Validation en cours de saisie

La vérification d’un champ, d’un groupe de champs ou du formulaire complet pendant que l’utilisateur le remplit. L’application choisit les champs à vérifier sans déclencher l’action prévue à l’envoi du formulaire.

### Validation partielle

La vérification d’une sélection de champs. Un champ obligatoire hors de cette sélection peut être absent sans provoquer d’**erreur de champ**.

### Soumission finale

L’envoi de données par lequel le client demande à l’application d’exécuter l’action prévue après validation complète. Une **demande de validation** peut porter sur tous les champs sans constituer une soumission finale.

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

### Locale de requête

La langue et, le cas échéant, la variante régionale choisies pour une requête parmi celles du **catalogue de messages**. Les vues et les réponses JSON partagent cette locale.

### Locale de référence

La locale qui définit les messages et les paramètres attendus dans le **catalogue de messages**.

## Journalisation

### Identifiant de requête

Une valeur qui permet de retrouver les événements produits pendant le traitement d’une même requête HTTP, même si plusieurs requêtes sont en cours.

## Développement

### Fixtures

Jeu de données d’exemple qui donne à l’application un état initial reproductible. Dans Journal, les fixtures peuvent par exemple décrire deux auteurs, leurs articles et les commentaires qu’ils ont échangés.

### Base de développement

La base locale d’une application qui conserve les données du développeur d’une **session de développement** à l’autre.

### Réinitialisation de la base de développement

Le remplacement du contenu de la **base de développement** par l’état initial de l’application, avec ou sans ses **fixtures**.

### Version de Bwf du projet

La version de Bwf choisie pour développer et construire une application. Deux projets sur une même machine peuvent utiliser des versions différentes de Bwf.

### Session de développement

La période pendant laquelle Bwf suit les modifications d’une application et les rend accessibles à une même URL locale. Une session peut couvrir plusieurs redémarrages du serveur et plusieurs changements de **version servie**.

### Module généré

Un module Bend que Bwf construit à la compilation à partir des sources de l’application. Le module `Gen/Types.bend` réunit les types du **contrat OpenAPI** et de la base migrée. Les imports `Gen/Routes.bend` et `Gen/Messages.bend` donnent accès aux **liaisons de route** et au **catalogue de messages**.

### Version servie

La version de l’application qui répond aux nouvelles requêtes HTTP. Si une sauvegarde introduit une erreur de compilation, la dernière version valide reste en service.

### Rechargement à chaud

La prise en compte d’une sauvegarde dans une **session de développement** qui a déjà servi une première version de l’application. La session reste ouverte même si le serveur redémarre.

### Délai de rechargement en développement

Le temps entre la sauvegarde d’une modification et la réception de la première réponse HTTP de la **version servie** qui reflète cette modification.

### Délai de diagnostic en développement

Le temps entre la sauvegarde d’une modification invalide et l’affichage de la première erreur de compilation qui se rapporte à cette sauvegarde.

### Durée de vérification des types

Le temps que Bend consacre à vérifier les déclarations de l’application et de ses dépendances pour une sauvegarde donnée. Cette durée exclut le chargement des sources, leur analyse syntaxique, la gestion du cache et la génération du programme.
