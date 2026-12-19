# Layouts et pages d’erreur par dossier

## Problème

Une application qui fournit un seul layout et deux pages d’erreur au démarrage doit reconstruire les règles de présentation de chaque section à la main. Une erreur de lecture SQL dans une barre de navigation oblige aussi à choisir et à construire une réponse depuis la vue.

## Solution

Le routeur généré compose les layouts associés à la route, applique les règles d’accès existantes et choisit la page d’erreur la plus proche qu’il peut rendre. Bend vérifie les appels générés. La requête HTTP ne parcourt jamais le disque.

## Scénarios utilisateur

1. Comme auteur d’une application, je veux déplacer le cadre du site hors du démarrage pour le retrouver avec les routes.
2. Comme développeur, je veux ajouter un menu à une section sans recopier l’en-tête global.
3. Comme auteur d’une page de connexion, je veux fournir un document indépendant pour choisir mes propres scripts.
4. Comme lecteur, je veux conserver l’état du menu lorsque je navigue dans la même section.
5. Comme lecteur, je veux repartir avec un état neuf quand je change d’organisation.
6. Comme développeur, je veux demander la locale et les paramètres du chemin avec leurs types OpenAPI.
7. Comme développeur, je veux partager la session déjà vérifiée avec le layout et détecter à la compilation une page publique incompatible.
8. Comme visiteur, je veux retrouver la navigation de la section en ouvrant une URL inconnue.
9. Comme auteur d’une action, je veux demander la page 404 locale si le contrat autorise le HTML.
10. Comme client API, je veux recevoir les représentations prévues par mon contrat sans déclencher de lectures du layout.
11. Comme développeur, je veux enchaîner les lectures SQL dans une tâche de layout ou d’action sans réécrire la gestion de chaque panne.
12. Comme utilisateur, je veux voir une page de secours même si la navigation dépend d’une base indisponible.
13. Comme auteur de formulaires, je veux conserver les erreurs de champ, les en-têtes et la protection CSRF.
14. Comme auteur d’une application existante, je veux migrer sans perdre l’accès au routeur explicite.

## Décisions d’implémentation

- Le générateur reconnaît les conventions de l’ADR 0019, conserve la correspondance OpenAPI des actions et émet des imports Bend statiques.
- L’action s’exécute avant les layouts. Les fragments, les réponses brutes et les documents autonomes échappent à la composition. Le titre le plus spécifique l’emporte.
- Un changement de racine charge un document complet. Dans une même racine, le navigateur conserve les éléments communs dont les paramètres restent identiques. Les régions AutoRefresh gardent leurs abonnements explicites.
- Les pages d’erreur sont pures. Le rendu remonte vers un ancêtre si la session ou un paramètre nécessaire manque. Une panne de layout interrompt la tâche et déclenche une 500 sans relancer le layout fautif.
- Une lecture SQL directe dans une tâche utilise la réponse d’échec du contrat de l’action ou l’erreur interne du layout. Les aides explicites restent utilisables pour personnaliser les erreurs.
- Pour les réponses 404 et 500 sans en-têtes personnalisés qui déclarent les trois formats d’erreur communs, BWF vérifie le schéma des trois représentations et négocie le format de l’erreur indépendamment du succès. Le HTML cherche la vue locale, JSON reçoit `statusCode` et `message` et le texte reçoit le message public.
- La forme `Action.Task<Gen.ExampleResponse>` et son bloc final `do Action.Task:` déduisent les deux types de la tâche et son exécution. Une redirection `return redirect(url("/"))` utilise une destination GET typée du contrat.

## Vérifications

Tester les réponses d’une application créée par la CLI, leurs statuts, leurs en-têtes et le HTML servi. Vérifier les erreurs à la compilation sur des contrats incompatibles. Exercer les requêtes typées avec PostgreSQL et les navigations dans un navigateur. Compléter les tests de rendu et les scénarios Journal existants.

## Hors périmètre

Les groupes de routes, un cache de résultats SQL partagé entre requêtes, les abonnements implicites et la récupération après un arrêt du processus restent hors périmètre.
