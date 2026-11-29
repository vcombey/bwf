# Indexer la réponse négociée par le format choisi

Une action qui sert plusieurs formats reçoit la représentation sélectionnée par BWF selon `Accept`, juste après son contexte. Le type généré `Response<format>` détermine le corps des statuts qui proposent plusieurs représentations. L’action construit une seule réponse et peut limiter ses lectures aux données du format demandé, comme les commentaires pour la page HTML d’un article. Bend vérifie la correspondance entre le format et le corps, et BWF garde la négociation de la requête et l’encodage de la réponse.

Cette décision remplace l’interface du contrôleur décrite dans l’[ADR 0004](0004-negociation-html-json.md). Pour une opération compatible HTMX, le contrôleur reçoit aussi l’indication de fragment après le format. BWF détermine cette indication pour le HTML selon l’[ADR 0002](0002-htmx-par-defaut.md).
