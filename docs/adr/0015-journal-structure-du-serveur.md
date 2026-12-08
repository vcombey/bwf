# Journaliser les événements du serveur en JSON Lines

BWF écrit un objet JSON par ligne sur la sortie standard du serveur. Le schéma est commun à `bwf dev` et à `bwf serve`, sur JavaScript et en natif. Un agent peut ainsi utiliser la même requête pour analyser un incident reproduit en local et les événements collectés en production. Le lanceur écrit les diagnostics de compilation sur la sortie d’erreur.

Le nom d’événement et les champs HTTP constituent un contrat pour les lecteurs du journal. Les noms des champs HTTP suivent les conventions d’OpenTelemetry. Un identifiant de requête relie l’erreur détectée par le framework au résultat HTTP même lorsque le serveur traite plusieurs requêtes simultanément. BWF enregistre le motif de route et des catégories d’erreur choisies par le framework. Les valeurs saisies par le client et les messages libres du pilote de base de données restent hors du journal.

Le déploiement choisit la collecte et la conservation du flux. Un développeur peut aussi l’enregistrer et l’interroger directement avec `jq`. [Format JSON Lines](https://jsonlines.org/) · [Conventions HTTP OpenTelemetry](https://opentelemetry.io/docs/specs/semconv/http/http-spans/)
