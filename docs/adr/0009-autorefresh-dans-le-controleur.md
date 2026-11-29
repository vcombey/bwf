# Activer Auto Refresh dans le contrôleur

Le contrôleur active Auto Refresh autour du bloc qui charge les données et produit le HTML d’une page ou d’un fragment. Seules les lectures exécutées dans ce bloc déterminent les dépendances de son rendu suivi. Cette frontière, reprise du fork IHP, rend la portée du suivi visible au même endroit que les lectures et permet d’utiliser le montage de route ordinaire.

Une région se rafraîchit indépendamment si sa propre action GET rend son fragment dans un bloc suivi. Le HTML produit directement dans le bloc suivi de la page suit l’abonnement de cette page.
