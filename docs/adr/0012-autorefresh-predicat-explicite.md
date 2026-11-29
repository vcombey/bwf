# Demander un prédicat à chaque activation d’Auto Refresh

BWF expose une seule entrée, `autoRefreshWith`. Le contrôleur fournit une fonction qui décide si les changements reçus justifient un nouveau rendu. Une fonction qui renvoie toujours `True` accepte chaque lot de changements concernant le rendu suivi.

Le guide montre cette fonction explicitement et explique son coût. Les changements de lignes restent à collecter, et chaque lot accepté relance les lectures et le rendu du GET, même quand le HTML obtenu est identique.

La table détermine le type de ses lignes. BWF génère cette association et le décodage depuis le même catalogue PostgreSQL que TypedSQL. Une décision peut porter sur un lot de plusieurs tables. Chaque insertion fournit la ligne complète après écriture, chaque suppression la ligne avant écriture et chaque modification les deux.
