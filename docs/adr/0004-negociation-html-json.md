# Négocier le HTML et le JSON à partir du contrat OpenAPI

L’[ADR 0006](0006-reponses-indexees-par-format.md) remplace l’interface du contrôleur décrite ici.

Une même opération peut déclarer `text/html` et `application/json` pour un statut. Bwf génère un constructeur qui reçoit les deux fonctions de rendu, chacune typée selon sa représentation. L’action charge les données en commun. Bwf évalue uniquement le rendu choisi.

Bwf choisit la représentation à partir d’`Accept` avant d’appeler l’action, afin qu’une requête refusée par un `406` ne déclenche aucune écriture. Les poids `q` et la précision des types demandés déterminent le choix. À préférence égale, Bwf sert le HTML, comme en l’absence d’`Accept`. L’opération ajoute `Accept` à `Vary`. [RFC 9110](https://www.rfc-editor.org/rfc/rfc9110.html#section-12.5.1)

Pour une réponse HTML, HTMX peut sélectionner un fragment selon les règles de l’[ADR 0002](0002-htmx-par-defaut.md). Auto Refresh demande explicitement du HTML lors de ses relectures.
