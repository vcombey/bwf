# Étude de faisabilité de BWF

22 novembre 2026

## Périmètre

BWF cible [Bend 2](https://github.com/bendlang/bend). Le flux de travail à reprendre d’IHP tient en quatre étapes. Écrire le schéma PostgreSQL, générer les types du modèle, associer des actions aux routes et écrire les vues et formulaires côté serveur. Les routes génèrent aussi leurs URL, ce qui évite de maintenir des chemins en double dans les vues. [Guide IHP](https://ihp.digitallyinduced.com/Guide/index.html)

La piste principale est un serveur Bend natif qui s’appuie sur les paquets HTTP et PostgreSQL de bend-kit. BWF apporterait surtout les conventions du projet, les vues HTML, les formulaires, l’intégration SQL et la génération de code. Démarrer avec le tag Bend [v2.0.40](https://github.com/bendlang/bend/releases/tag/v2.0.40) comme version à valider, puis figer les versions compatibles des paquets Hub et du compilateur en CI.

## Ce qu’on peut réutiliser

| Besoin | Candidat | Points à vérifier |
| --- | --- | --- |
| HTTP, URL, octets, JSON | [bend-kit](https://github.com/paymog/bend-kit) (Apache-2.0), notamment HTTP `0.39.2.0` et ses paquets URL, Bytes et JSON | Serveur HTTP/1.1. Vérifier limites, délais, requêtes concurrentes, fermeture propre, headers répétés et streaming. Aligner les versions des types partagés. |
| Routage et middleware | [bend-kit Router](https://github.com/paymog/bend-kit/tree/main/router) et [Camber](https://github.com/paymog/bend-kit/tree/main/camber) `0.16.1.1` | Camber fournit routes préparées, groupes, hooks et décodage typé. BWF doit encore proposer des types d’action ergonomiques, des paramètres d’URL typés et la génération des liens. |
| PostgreSQL | [bend-kit Postgres](https://github.com/paymog/bend-kit/tree/main/postgres) `0.3.1.1` | Le client annonce TLS, SCRAM, requêtes paramétrées et pool. Les résultats arrivent en colonnes texte. Vérifier le retour des connexions après erreur et rollback, les transactions, les délais, le recyclage du pool et la validation des certificats. |
| PostgreSQL de repli | [libpq](https://www.postgresql.org/docs/current/libpq-exec.html) via effets C ou [Bun.SQL](https://bun.com/docs/runtime/sql) derrière un adaptateur | libpq conserve une cible native avec un pont FFI à maintenir. Bun fournit pool, transactions et requêtes paramétrées mais entraîne une frontière JS/Bend à concevoir et tester. |
| HTTP de repli | [Bun.serve](https://bun.com/docs/runtime/http/server), avec un adaptateur qui appelle les handlers compilés en JS | Valider l’appel à un handler Bend effectif, le passage des octets, les erreurs et la concurrence. Chaque requête doit garder son contexte, y compris au retour d’un appel SQL. |
| Migrations et introspection | [dbmate](https://github.com/amacneil/dbmate), [information_schema](https://www.postgresql.org/docs/current/information-schema.html) et les catalogues PostgreSQL | Réutiliser dbmate pour appliquer les migrations. Générer les types depuis une base jetable migrée en CI. Inspecter clés et relations dans le catalogue quand les vues standard ne suffisent pas. |
| Sécurité et ops | [bend-kit Crypto](https://github.com/paymog/bend-kit/tree/main/crypto), [Notch](https://github.com/paymog/bend-kit/tree/main/notch), [Caddy](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy) | Crypto fournit des primitives via OpenSSL. BWF doit définir les politiques de session et de CSRF. Caddy peut terminer TLS et exposer le serveur en HTTPS. |
| Interactivité | [htmx](https://htmx.org/docs/) | Permet de renvoyer des fragments HTML depuis les mêmes contrôleurs. Pour des mises à jour déclenchées par d’autres clients, ajouter ensuite un canal SSE et une source d’événements. |
| Autres projets Bend | [Bendo](https://github.com/opencoredev/bendo), [ezhttp](https://github.com/Emerging-Patterns/ezhttp), [stiff](https://github.com/fraylabs/stiff) (MIT) | Bendo est un framework pré-alpha inspiré de Hono, avec des exemples de routage et de validation. ezhttp est une autre option HTTP/1.1 avec cookies et CORS. stiff couvre routage, streaming et SQLite. Leurs versions Bend diffèrent. Tester chacune avec son propre verrouillage avant de combiner des composants. |

## Ce qu’il reste à construire

| Priorité | Brique BWF | Travail |
| --- | --- | --- |
| MVP | Projet et boucle de dev | Créer un squelette `App/Controller`, `App/View`, `App/Model`, `db/migrations`. Fournir les commandes de démarrage, migration, génération, test et build. Mettre en cache les dépendances et documenter les outils système. Commencer par le redémarrage au changement de fichier. |
| MVP | Contrôleurs et routes | Définir le contexte de requête, les types d’action, les réponses HTML/JSON/redirection, les erreurs 400/404/405/500 et des liens générés. Vérifier que les paramètres typés font l’aller-retour entre génération d’URL et lecture côté routeur. |
| MVP | Vues et formulaires | Créer un type `Html`, des layouts et composants de formulaire. Échapper texte et attributs, contrôler les URL et réserver un accès explicite au HTML brut. Décoder les champs, afficher les erreurs par champ et réafficher les valeurs saisies. Commencer par une API Bend avec des fonctions. |
| MVP | Données et codegen | Générer les records, identifiants et décodeurs depuis PostgreSQL. Commencer par les types utilisés dans l’exemple et SQL paramétré. Gérer `NULL`, erreurs de contrainte, transactions et pools. Tester la dérive entre schéma migré et modèles générés. |
| MVP | Sécurité et tests | Ajouter protection CSRF sur les mutations de formulaires, validations d’entrée, limites des corps et délais. Tester échappement, routes, formulaires et erreurs SQL avec une vraie base. Ajouter un test navigateur pour le CRUD. |
| Avant app publique avec comptes | Sessions et auth | Stockage, expiration et rotation des sessions, cookies Secure/HttpOnly/SameSite, connexion/déconnexion, hachage de mots de passe robuste, rôles et autorisation par ressource, limitation des tentatives et récupération de compte. Prévoir l’isolation entre utilisateurs. |
| Avant production | Exploitation | Logs de requête sans secrets, configuration par environnement, contrôle de santé, arrêt gracieux, politique de migration et de rollback, métriques, tests de charge et déploiement reproductible. Compléter selon l’usage avec fichiers statiques, cache, multipart et uploads. |
| Après MVP | Confort IHP | Générateur CRUD, pagination, associations, requêtes typées plus riches, éditeur de schéma, syntaxe HTML proche de HSX, rechargement navigateur et documentation. [Vues et HSX dans IHP](https://ihp.digitallyinduced.com/Guide/view.html) |
| Après MVP | Temps réel et intégrations | SSE ou WebSockets, invalidation par données modifiées, jobs, e-mails, stockage objet, internationalisation et OAuth selon les besoins. Reprendre l’idée d’Auto Refresh une fois le rendu stable. [Auto Refresh dans IHP](https://ihp.digitallyinduced.com/Guide/auto-refresh.html) |

## Les trois difficultés à trancher tôt

1. **Effets et concurrence.** Les sockets et connexions sont manipulées comme des ressources affines. Il faut rendre la connexion au pool sur chaque chemin prévu, y compris erreur et rollback. Valider plusieurs requêtes en parallèle, une déconnexion pendant un traitement, une saturation du pool, une requête lente et l’arrêt du serveur. Tester sur les cibles effectivement distribuées. [Guide Bend](https://github.com/bendlang/bend/blob/main/guide/GUIDE.md)
2. **Correspondance SQL–Bend.** Les données qui arrivent à l’exécution doivent être décodées même si le schéma a servi à générer les types. Commencer par identifiants, texte, booléens et champs optionnels. Documenter les types SQL non pris en charge. Étendre ensuite aux dates, décimaux, UUID, enums et relations. Les erreurs doivent remonter au formulaire ou au contrôleur avec leur contexte.
3. **Ergonomie et stabilité du compilateur.** Les versions de Bend et les imports Hub doivent s’accorder. Mesurer le temps d’une recompilation après un changement de vue. Pour HSX, évaluer plus tard un préprocesseur qui produit du Bend avec des diagnostics pointant vers le fichier source. Éviter de lier la première version du framework à une extension du compilateur.

## Ordre de réalisation

1. Monter deux petits essais avec une version de Bend figée. Servir une page via bend-kit HTTP/Camber, puis exécuter une requête PostgreSQL paramétrée et une transaction sur une base locale. Exercer les cas d’erreur et la concurrence, puis prendre une décision sur les adaptateurs.
2. Construire l’exemple de tâches avec une migration, un modèle généré, des routes de liste/création/modification/suppression et un formulaire invalide qui affiche ses erreurs. Garder les contrôleurs et vues en Bend dans les deux architectures envisagées.
3. Rendre le parcours reproductible depuis un clone vide. Démarrer PostgreSQL, appliquer les migrations, générer les types, lancer le serveur, tester le CRUD et redémarrer en conservant les données.
4. Ajouter les sessions et les conventions de déploiement avant de mettre une application avec des utilisateurs en ligne. Garder HSX, le query builder avancé et le temps réel pour la suite.

## Vérifications de cette étude

- Exécutable officiel Bend 2.0.40 démarré sur Linux ARM64. Le [serveur HTTP minimal officiel](https://github.com/bendlang/bend/blob/0e2f38f759cc830849e489307f3d256a7d148288/demos/io_http_server/main.bend) a été compilé vers JavaScript et a répondu à une requête HTTP locale sous Bun 1.4.2.
- Le serveur HTTP de bend-kit, son client PostgreSQL et les chemins natifs restent à valider ensemble. Les versions de paquets citées correspondent à celles documentées dans les sources amont consultées.
