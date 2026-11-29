# Rejouer le GET de l’abonnement avec le contrôle d’accès

L’abonnement de rendu conserve côté serveur le GET qui l’a créé. Pour actualiser la vue, BWF repasse ce GET par le routage et le contrôle d’accès afin d’appliquer les droits du lecteur au moment du nouveau rendu.

Une demande de rafraîchissement désigne un abonnement existant. Le serveur détermine le GET à partir de cet abonnement et cesse de lui envoyer du HTML si le lecteur a perdu l’accès.

Le serveur lie cet identifiant à la session qui a reçu le premier GET. Une seconde session présentant le même identifiant ne reçoit aucun HTML. Pour un visiteur sans session applicative, un cookie HttpOnly assure ce rattachement.
