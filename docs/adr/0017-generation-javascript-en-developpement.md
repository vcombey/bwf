---
status: accepted
---

# Réutiliser le JavaScript entre deux sauvegardes sous Bun

Sur Journal au commit `9fdee06`, une modification du contrôleur de `/healthz` a demandé en médiane 4,35 s pour générer le JavaScript et 209 ms pour vérifier les types sur la machine Codex Cloud de référence. Accélérer uniquement la vérification laisserait le coût de génération presque entier.

Dans `bwf dev` sous Bun, la session de compilation restera ouverte entre les sauvegardes. Elle pourra réutiliser le JavaScript produit pour chaque déclaration et renoncer à certaines optimisations globales, quitte à produire un programme de développement plus volumineux ou plus lent à exécuter. La compilation de production conservera ses optimisations. Les deux chemins devront respecter les garanties de l’[ADR 0016](0016-verification-incrementale-en-developpement.md).

## Dépendances entre les étapes

La session conservera en mémoire les résultats des étapes de compilation et les dépendances qui permettent de les réutiliser. Les nouveaux caches auront la durée de vie de cette session.

| Étape | Quand refaire le travail |
|---|---|
| Tailwind | Quand les classes détectées ou une autre entrée de Tailwind changent. |
| OpenAPI | Quand le contrat ou ses dépendances changent, régénérer le contrat entier et comparer les déclarations et les métadonnées produites pour déterminer les consommateurs affectés. |
| TypedSQL | Réanalyser chaque requête dont le texte, les paramètres, les modèles ou la projection changent. Une modification des migrations invalide toutes les analyses SQL. |
| Bend | Analyser à nouveau les modules modifiés, actualiser les imports affectés et revérifier les déclarations modifiées ainsi que celles qui dépendent des éléments modifiés. |
| JavaScript | Régénérer les fragments affectés et recalculer les structures globales qui en dépendent. Reprendre la génération complète si la réutilisation est incertaine. |

Si une requête passe d’une liaison `<-` à une expression passée directement à une fonction, son analyse SQL peut rester valide. Bend doit tout de même vérifier le nouvel usage du résultat.

Une nouvelle spécialisation peut modifier les fonctions accessibles depuis `main` et les tables d’appels du programme. Un fichier source inchangé peut donc nécessiter une nouvelle génération. Les adaptations du compilateur seront isolées dans des correctifs versionnés et testées contre la version officielle de Bend.

## Redémarrage du serveur

Les notifications du système de fichiers déclencheront la prise en compte des sauvegardes. Une vérification complémentaire couvrira les événements perdus et les remplacements atomiques. Le serveur Bun redémarrera après une compilation valide pour que chaque version démarre avec un état propre. Le coût de cette étape sera mesuré séparément avant d’envisager un remplacement du code dans le processus en cours.

## Validation sur Journal

Les cibles indicatives à chaud sous Bun sont de 20 ms pour la vérification des types et de 200 ms de la sauvegarde à la réponse HTTP actualisée sur une modification ordinaire de contrôleur ou de vue. Pour une erreur de type locale, la cible est de 100 ms de la sauvegarde au diagnostic. La durée de vérification exclut la gestion du cache que le compteur `checkMs` inclut.

Chaque comparaison avant et après se fera sur la même machine Codex Cloud `bwf`, avec les mêmes modifications de Journal. Pour chaque scénario, conserver les mesures brutes de 30 essais, leur médiane et leur p95. Isoler le démarrage à froid et contrôler le contenu de la réponse ou du diagnostic pour chaque sauvegarde. Les gains de temps devront s’accompagner des tests de correction de l’[ADR 0016](0016-verification-incrementale-en-developpement.md).
