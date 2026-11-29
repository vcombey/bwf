# Partager le protocole WebSocket AutoRefresh entre Bun et le serveur natif

Un onglet ouvre une seule WebSocket. La page et ses régions autonomes gardent chacune un abonnement. Après la validation d’une écriture, le serveur relit les vues concernées avec la session du lecteur et adresse le HTML modifié à l’abonnement correspondant.

Bun et le serveur natif utilisent le même protocole de navigateur, avec les mêmes règles d’abonnement, d’invalidation et de reconnexion. Bwf prolonge ainsi le multiplexage natif déjà en place. L’application déclare les mêmes vues et régions sur les deux cibles.
