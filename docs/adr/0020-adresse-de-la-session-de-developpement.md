---
status: accepted
---

# Garder la même URL pendant toute la session de développement

Deux projets doivent pouvoir démarrer en parallèle. À l’inverse, changer de port à chaque redémarrage du serveur laisserait l’onglet du développeur ouvert sur une adresse périmée. La session de développement choisira donc son adresse au démarrage et la conservera quand le serveur redémarrera après une sauvegarde, comme le prévoit l’[ADR 0017](0017-generation-javascript-en-developpement.md).

Par défaut, `bwf dev` écoutera sur `127.0.0.1` et essaiera les ports successifs à partir de 18088 en cas de conflit. Un port demandé par `--port` ou `BWF_PORT` sera impératif. Si ce port est occupé, la commande expliquera comment revenir au choix automatique. En production, `bwf serve` conservera un port déterministe.

Le lanceur annoncera l’URL locale dès que le serveur aura confirmé l’écoute. Le terminal affichera les durées de compilation et de démarrage, le changement éventuel de port et les résultats des rechargements. Les détails du compilateur seront disponibles avec `--verbose`. Les outils conserveront l’accès aux événements JSON du serveur définis par l’[ADR 0015](0015-journal-structure-du-serveur.md).

La session réservera le socket et le transmettra au serveur à chaque redémarrage. Une simple vérification de disponibilité laisserait deux projets choisir le même port entre le contrôle et la mise en écoute. Le point d’entrée de l’application gardera l’appel au serveur, son adresse, sa configuration et la lecture typée du port via `Env`. Le programme compilé pourra donc aussi démarrer directement.

Le terminal interactif présentera les événements du serveur sous une forme lisible. L’option `--json` et la redirection de la sortie standard conserveront le format JSON Lines. Les diagnostics de compilation resteront sur la sortie d’erreur.
