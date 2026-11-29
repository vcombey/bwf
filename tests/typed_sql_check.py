"""Exercise compile-time failures through the regular bwf check command."""
from pathlib import Path
import re
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]

SOURCE = '''import Base

def check(db: String, id: Bool) -> IO(Unit):
  do IO<Unit>:
    article <- sql(db) """
      QUERY
    """
    return Unit{}
'''

RECORD_SOURCE = SOURCE.replace('def check(', '''type Article is Data:
  Article{id: String, title: String}

def check(''').replace('sql(db)', 'sql(db) as Article')


def main():
    with TemporaryDirectory(prefix='bwf-test-sql-') as directory:
        entry = Path(directory) / 'Check.bend'
        for source, query, expected in (
            (SOURCE, 'SELECT title FROM articles WHERE id = ${id}', ('expected : String', 'observed : Bool', f'{entry}:6:45')),
            (SOURCE, 'SELECT missing FROM articles', ('column "missing" does not exist', f'{entry}:5:16')),
            (RECORD_SOURCE, 'SELECT id, body FROM articles', ('missing columns: title', 'unexpected columns: body', f'{entry}:8:16')),
            (RECORD_SOURCE, 'SELECT id, title AS id FROM articles', ('duplicate result labels: id', f'{entry}:8:16')),
            (RECORD_SOURCE, 'SELECT id, NULL::text AS title FROM articles', ('expected : String', 'observed :', 'Maybe', f'{entry}:8:16')),
        ):
            entry.write_text(source.replace('QUERY', query))
            result = subprocess.run([ROOT / 'scripts/bwf', 'check', '--entry', entry],
                                    capture_output=True, text=True, cwd=ROOT)
            output = result.stdout + result.stderr
            assert result.returncode != 0, output
            assert all(message in output for message in expected), output
    print('PASS TypedSQL reports invalid SQL, incompatible types and record labels at the authored source')

def check_analysis():
    sys.path.insert(0, str(ROOT / 'scripts'))
    from sql_analysis import infer, query_tree
    from typed_sql import read_tables

    cli = runpy.run_path(str(ROOT / 'scripts/bwf'))
    with cli['build_database']() as db:
        article = [False] * 9
        user = [False, False, False, False, True, True]
        cases = [
            ('SELECT * FROM articles WHERE id = $1', 'optional', article),
            ('SELECT * FROM articles ORDER BY id LIMIT 1 OFFSET 1', 'optional', article),
            ('SELECT * FROM articles ORDER BY title FETCH FIRST 1 ROW WITH TIES', 'many', article),
            ('SELECT COUNT(*) FROM articles', 'one', [False]),
            ('SELECT COUNT(*) FROM articles LIMIT $1', 'optional', [False]),
            ('SELECT COUNT(*) FROM articles HAVING COUNT(*) > 0', 'optional', [False]),
            ('SELECT title, COUNT(*) FROM articles GROUP BY title', 'many', [False, False]),
            ('SELECT title, COUNT(*) FROM articles GROUP BY ROLLUP(title)', 'many', [True, False]),
            ('SELECT a.title, b.title FROM articles a LEFT JOIN articles b ON b.id = a.id', 'many', [False, True]),
            ('SELECT a.title, u.email FROM articles a RIGHT JOIN users u ON a.author_id = u.id', 'many', [True, False]),
            ('SELECT a.title, u.email FROM articles a FULL JOIN users u ON a.author_id = u.id', 'many', [True, True]),
            ('SELECT a.*, u.* FROM articles a JOIN users u ON a.author_id = u.id', 'many', article + user),
            ("SELECT a.title, COALESCE(u.email, ''), ROW_NUMBER() OVER () FROM articles a LEFT JOIN users u ON a.author_id = u.id", 'many', [False] * 3),
            ('WITH found AS (SELECT * FROM articles WHERE $1 = id) SELECT * FROM found', 'optional', article),
            ('WITH found AS (SELECT * FROM articles WHERE id = $1) SELECT * FROM (SELECT * FROM found) nested', 'optional', article),
            ('SELECT * FROM articles NATURAL JOIN users', 'many', article + user[1:]),
            ('SELECT id FROM articles UNION ALL SELECT NULL::text LIMIT 1', 'optional', [True]),
            ('INSERT INTO articles (id, author_id, title, body) VALUES ($1, $2, $3, $4) RETURNING *', 'optional', article),
        ]
        for sql, cardinality, nullable in cases:
            params, columns = db.describe(sql, origins=True)
            frozen, tree = db.analyze(sql, params)
            assert db.describe(frozen, origins=True, parameter_oids=params) == (params, columns), sql
            assert infer(db, tree, len(columns)) == (cardinality, nullable), sql
            if ' JOIN ' in sql:
                older_tree = re.sub(r' :varnullingrels \(b(?: \d+)*\)', '', tree)
                assert infer(db, older_tree, len(columns)) == (cardinality, nullable), sql
        def dependencies(sql):
            _, tree = db.analyze(sql, [])
            return read_tables(db, query_tree(tree))

        assert dependencies('WITH a AS (SELECT author_id FROM articles) SELECT * FROM a '
                            'WHERE EXISTS (SELECT 1 FROM users WHERE id=a.author_id)') == ['articles', 'users']
        assert dependencies('SELECT 1') == []
        db.execute('CREATE VIEW visible_titles AS SELECT title FROM articles')
        assert dependencies('SELECT * FROM visible_titles') == ['*']
        db.execute('ALTER TABLE users ENABLE ROW LEVEL SECURITY')
        assert dependencies('SELECT email FROM users') == ['*']
        sql = 'SELECT * FROM articles WHERE id = $1'
        params, columns = db.describe(sql, origins=True)
        frozen, _ = db.analyze(sql, params)
        returning = 'UPDATE articles SET title = $1 RETURNING *'
        update_params, update_columns = db.describe(returning, origins=True)
        frozen_update, _ = db.analyze(returning, update_params)
        db.execute('alter table articles add column added_later text')
        assert db.describe(frozen, origins=True, parameter_oids=params) == (params, columns)
        assert db.describe(frozen_update, origins=True, parameter_oids=update_params) == (update_params, update_columns)
        assert len(db.describe(sql, origins=True)[1]) == len(columns) + 1
    print('PASS PostgreSQL analysis of cardinality, nullability and frozen stars across schema changes')


if __name__ == '__main__':
    main()
    check_analysis()
