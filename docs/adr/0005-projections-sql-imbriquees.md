# Projeter des colonnes SQL vers des records imbriqués

Les actions de Journal utilisent les mêmes records générés par OpenAPI pour la lecture SQL et le rendu. Elles déclarent le type cible avec `sql … as Record` et nomment les colonnes imbriquées avec des alias SQL comme `"article.author.username"`. TypedSQL vérifie les colonnes et leurs types au build, puis construit le record à partir de chaque ligne. Un objet JSONB intermédiaire reporterait la vérification de sa structure à l’exécution.
