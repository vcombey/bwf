"""Exercise the public CLI against disposable, project-owned PostgreSQL clusters."""
import os
from pathlib import Path
import subprocess
import tempfile

import cli

root = Path(__file__).resolve().parents[1]
cli.cli = root / 'scripts/bwf'
cli.env = dict(os.environ, BEND_LIB=str(root / '.bwf/bend-lib'),
               DATABASE_URL='postgresql://127.0.0.1:1/never_use_this')
pg = Path(subprocess.check_output([root/'scripts/bend-tool', 'BuildPostgres', 'locate', ''], text=True).strip())


def exercise(app):
    def db(*args, ok=True):
        return cli.invoke(app, 'db', *args, ok=ok)

    def sql(query):
        return subprocess.check_output([cli.cli, 'db', 'console'], input='\\pset tuples_only on\n\\pset format unaligned\n\\set ON_ERROR_STOP on\n'+query+';\n',
                                       cwd=app, env=cli.env, text=True).strip().splitlines()[-1]

    fixture = app/'Fixtures.sql'
    assert fixture.exists() and 'not required' in cli.invoke(app, 'doctor')
    (app/'Migrations/000.sql').write_text("""
    CREATE TABLE z_parent(id int PRIMARY KEY, name text, note text GENERATED ALWAYS AS (upper(name)) STORED);
    CREATE TABLE children(id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, parent int REFERENCES z_parent, tags text[]);
    CREATE TABLE private_rows(token text);
    CREATE TABLE bwf_sessions(token text);
    """)
    with (app/'.bwf-project').open('a') as f:
        f.write('\nfixtures.exclude=private_rows\n')
    initial = """INSERT INTO z_parent VALUES (1, 'Ada''s notes');
INSERT INTO children (parent, tags) VALUES (1, ARRAY['two words', 'à']), (1, NULL);
INSERT INTO private_rows VALUES ('omit this row');
INSERT INTO bwf_sessions VALUES ('omit this session');
"""
    fixture.write_text(initial)
    assert 'Loaded Fixtures.sql' in db('check')
    assert not (app/'.bwf/postgres').exists()
    assert 'Loaded Fixtures.sql' in cli.invoke(app, 'test', BWF_DEV_DATABASE='0')
    assert not (app/'.bwf/postgres').exists()
    with cli.dev(app, '--json') as log:
        port = cli.listening(log)
        assert sql('SELECT count(*) FROM children') == '2'
        fixture.write_text(initial + "INSERT INTO z_parent VALUES (2, 'New');\n")
        log.until('Fixtures.sql changed')
        assert sql('SELECT count(*) FROM z_parent') == '1'
        db('reset')
        assert cli.listening(log) == port
        cli.check_page(port, 'fixtureapp')
        assert sql('SELECT count(*) FROM z_parent') == '2'
        fixture.write_text('INSERT INTO z_parent (missing) VALUES (1);')
        assert 'Fixtures.sql:1' in db('reset', ok=False)
        assert 'Fixtures.sql:1' in db('check', ok=False)
        assert sql('SELECT count(*) FROM z_parent') == '2'
        cli.invoke(app,'check')
        db('dump')
        saved = fixture.read_text()
        assert 'OVERRIDING SYSTEM VALUE' in saved and 'setval' in saved
        assert saved.index('public.z_parent') < saved.index('public.children')
        for excluded in ['bwf_sessions','bwf_migrations','bwf_runtime','private_rows','omit this','ALTER TABLE']:
            assert excluded not in saved
        db('reset')
        assert cli.listening(log) == port
        db('dump')
        assert saved == fixture.read_text()
        assert sql("SELECT note FROM z_parent WHERE id=1") == "ADA'S NOTES"
        assert sql("WITH x AS (INSERT INTO children (parent) VALUES (1) RETURNING id) SELECT id FROM x") == '3'
        db('reset','--no-fixtures')
        assert cli.listening(log) == port
        assert sql('SELECT count(*) FROM z_parent') == '0'
    with cli.dev(app,'--json') as log:
        cli.listening(log)
        assert sql('SELECT count(*) FROM children') == '0'
    # An export cannot silently discard the existing file on dependency errors.
    sql('CREATE TABLE a (id integer PRIMARY KEY, b integer); CREATE TABLE b (id integer PRIMARY KEY, a integer REFERENCES a); ALTER TABLE a ADD FOREIGN KEY (b) REFERENCES b; SELECT 1')
    assert 'Circular foreign keys' in db('dump', ok=False)
    assert fixture.read_text() == saved
    fixture.unlink()
    db('check')
    db('reset')
    print('PASS fixture lifecycle, isolation, live reset, rollback, deterministic dump and exclusions')


with tempfile.TemporaryDirectory(prefix='bwf-db-',dir='/tmp') as tmp:
    app = Path(tmp).resolve()/'fixtureapp'
    cli.invoke(Path(tmp), 'new', app.name)
    try:
        exercise(app)
    finally:
        data = app/'.bwf/postgres'
        if (data/'postmaster.pid').exists():
            subprocess.run([pg/'pg_ctl','-D',data,'-m','fast','-w','stop'],check=True)
