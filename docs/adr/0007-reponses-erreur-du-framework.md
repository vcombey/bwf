# Configurer les réponses d’erreur du framework dans l’application

L’[ADR 0019](0019-layouts-et-pages-erreur-par-dossier.md) remplace le choix d’un emplacement unique pour les vues HTML. Les règles de négociation ci-dessous restent en vigueur.

L’application peut fournir au même endroit des vues HTML pour les réponses `404` et `500` produites par Bwf. Bwf fournit une page HTML autonome par défaut et un corps JSON stable lorsque le client préfère le JSON via `Accept`. Une action peut réutiliser ces vues et continue à servir les formats et les corps déclarés dans son contrat OpenAPI.

La configuration s’applique au `404` de routage et aux `500` traités par Bwf dans le dispatch. Les vues personnalisées suivent la règle ordinaire du layout. Si le client refuse HTML et JSON, Bwf conserve le statut et sert le message en texte brut si `Accept` l’autorise, ou un corps vide dans les autres cas.
