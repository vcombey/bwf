# Rendre la navigation HTMX et morphdom standard pour les pages Bwf

La racine `<html hx-boost="true">` du layout Bwf active la navigation HTMX et les mises à jour morphdom pour les liens et formulaires ordinaires. Il conserve les éléments communs de l’application pendant une navigation interne. Une interaction peut déclarer une cible spécifique ou désactiver le boost.

Une action de page expose une représentation HTML typée dans OpenAPI. L’URL de la page sert aussi son contenu principal lorsque la requête HTMX cible cette zone. Une navigation directe ou une restauration d’historique reçoit la page complète. Les en-têtes qui font varier la représentation figurent dans `Vary`. Une action de modale ou de région autonome peut déclarer son propre GET et sa réponse fragment. Si l’opération propose aussi du JSON, la [négociation du format](0004-negociation-html-json.md) précède le choix entre page et fragment.

La destination d’une redirection reste une route typée. Une redirection de fragment utilise `200` avec `HX-Location` pour ouvrir la page par un GET HTMX. Une navigation ordinaire reçoit `303`.

Les réponses HTMX et AutoRefresh partagent le moteur morphdom. L’état local d’une région est associé à la ressource affichée. Un rafraîchissement conserve le focus et le brouillon de cette ressource. Changer de ressource réinitialise l’état dans la région. Une soumission réussie efface le brouillon soumis dans son onglet.

Bun et le serveur natif exposent le même comportement HTMX et morphdom côté navigateur. La parité du transport AutoRefresh est décrite dans [l’ADR 0003](0003-autorefresh-websocket.md).
