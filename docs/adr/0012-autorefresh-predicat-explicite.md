# Demander un prédicat à chaque activation d’Auto Refresh

BWF expose une seule entrée, `autoRefreshWith`. Le contrôleur fournit une liste de tables et une fonction qui décide si les changements reçus justifient un nouveau rendu. Une fonction qui renvoie toujours `True` accepte chaque lot de changements des tables déclarées.

Le guide montre cette fonction explicitement et explique son coût. Les changements de lignes restent à collecter, et chaque lot accepté relance les lectures et le rendu du GET, même quand le HTML obtenu est identique.

La table détermine le type de ses lignes. BWF génère cette association et le décodage depuis le même catalogue PostgreSQL que TypedSQL. Une décision peut porter sur un lot de plusieurs tables. Chaque insertion fournit la ligne complète après écriture, chaque suppression la ligne avant écriture et chaque modification les deux.

Le Journal utilise `Db.watch_lists`. Les tables déclarées déterminent le nombre et le type des paramètres du prédicat. Chaque paramètre est la liste des opérations de sa table dans le lot. La décision peut utiliser plusieurs listes ensemble. L’API `Db.watch` conserve l’accès au lot entrelacé pour les décisions qui dépendent de l’ordre entre tables.
