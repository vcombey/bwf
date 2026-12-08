# Renvoyer les erreurs de champ avec le formulaire rendu

BWF génère les identifiants des champs depuis le contrat OpenAPI afin que Bend vérifie les champs ciblés par le contrôleur. Une action qui rejette un formulaire renvoie le HTML avec les valeurs soumises et leurs erreurs en HTTP 422, sous forme de page pour un POST classique et de fragment pour HTMX. Les deux parcours partagent le rendu HTML des erreurs et le client HTMX préserve les valeurs saisies après le départ de la requête.
