# Activer Auto Refresh dans le contrôleur

Le contrôleur active Auto Refresh autour du bloc qui charge les données et produit le HTML d’une page ou d’un fragment. Le contrôleur déclare explicitement les tables qui réveillent cet abonnement et le prédicat qui décide du rendu. Ajouter une lecture SQL laisse cette déclaration intacte. Le montage de route reste ordinaire.

Une région se rafraîchit indépendamment si sa propre action GET rend son fragment dans un bloc suivi. Le HTML produit directement dans le bloc suivi de la page suit l’abonnement de cette page.
