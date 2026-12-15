---
status: accepted
---

# Installer la commande bwf une fois et choisir la version de Bwf par projet

Un lien vers un clone du framework rend la commande disponible, mais déplacer ce clone casse le lien et le mettre à jour peut changer les outils de tous les projets. Nous distribuerons un exécutable `bwf` pour macOS et Linux, sur ARM64 et x86_64, via Homebrew et un installateur à partir des versions publiées sur GitHub. Un développeur pourra créer et lancer une application sans conserver de clone du framework.

Chaque projet fixera sa version de Bwf. La commande installée retrouvera cette version et la téléchargera au besoin. Mettre à jour la commande laissera les projets existants sur la version qu’ils ont choisie. En contrepartie, plusieurs versions pourront occuper de l’espace sur la même machine et la première utilisation d’une version absente pourra nécessiter le réseau.

Après `bwf new my-site`, le développeur pourra suivre les deux commandes affichées, `cd my-site` puis `bwf dev`. Bwf fournira ou téléchargera les outils et ressources du projet initial et indiquera comment installer tout prérequis système indispensable qui manque. La première page ne demandera ni installation manuelle de paquets npm ni serveur PostgreSQL.

La version exacte sera inscrite dans `.bwf-project` et suivie avec les sources. Le lanceur choisira une distribution vérifiée et partagée par les projets de même version. Après préparation, les outils et la bibliothèque du projet initial fonctionneront hors ligne. `bwf self-update` mettra à jour la commande globale. `bwf upgrade` et `bwf migrate-project` présenteront les modifications du projet avant leur application explicite. Depuis un répertoire extérieur à un projet, `bwf dev` expliquera comment en créer un.
