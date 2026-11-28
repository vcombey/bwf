#!/usr/bin/env python3
"""Run a pinned port of IHP's TypedSQL specs against Bwf, Bend, and PostgreSQL."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from contextlib import nullcontext
import json
import os
from pathlib import Path
import re
import runpy
import select
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Barrier
import time
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / 'tests/fixtures/ihp_typed_sql'
sys.path.insert(0, str(ROOT / 'scripts'))

from bsx import bend_source
from sql_analysis import infer
from typed_sql import queries


def load(name):
    return json.loads((FIXTURES / (name + '.json')).read_text())


def imports(entry):
    modules = (('Sql', 'libs/sql/Sql.bend'), ('Json', 'libs/json/Json.bend'))
    return 'import Base\n' + ''.join(
        f'import {os.path.relpath(ROOT / path, entry.parent)} as {alias}\n'
        for alias, path in modules
    ) + '\n'


def compile_source(entry, db, source, *arguments):
    entry.write_text(imports(entry) + source)
    try:
        with bend_source(entry, lambda: nullcontext(db), {}) as lowered:
            result = subprocess.run(['bend', lowered, *arguments], capture_output=True,
                                    text=True, timeout=60, cwd=ROOT)
            return result.returncode, result.stdout + result.stderr
    except (RuntimeError, ValueError) as error:
        return 1, str(error)


def query_definition(name, case):
    result_type = f"Result<&2, &2, String, {case['type']}>"
    return (
        f"def {name}(db: String{case.get('params', '')}) -> IO({result_type}):\n"
        f"  do IO<{result_type}>:\n"
        f"    actual <- sql(db) \"\"\"\n      {case['sql']}\n    \"\"\"\n"
        "    return actual\n\n"
    )


def compile_case(db, entry, case):
    code, output = compile_source(entry, db, query_definition('probe', case), '--check-only')
    if case.get('gap'):
        observed = case['observed']
        matches = code == 0 if observed == 'accepted' else code != 0 and observed in output
        assert matches, f"known gap changed or failed for a new reason\n{output}"
        return 'GAP'
    if rejection := case.get('reject'):
        assert code != 0 and rejection in output, output or 'unexpectedly accepted'
        for fragment in case.get('diagnostics', []):
            assert fragment in output, output
    else:
        assert code == 0, output
    if 'canonical' in case:
        frozen, _ = db.analyze(case['sql'], [])
        assert case['canonical'] in frozen, frozen
    return 'PASS'


def analysis_case(db, case):
    sql = case['sql']
    params, columns = db.describe(sql, origins=True)
    expanded, tree = db.analyze(sql, params)
    expanded_params, expanded_columns = db.describe(expanded, origins=True, parameter_oids=params)
    assert expanded_params == params, expanded
    assert [column[1:] for column in expanded_columns] == [column[1:] for column in columns], expanded
    if 'canonical' in case:
        assert case['canonical'] in expanded, expanded
    if 'nullable' in case:
        _, actual = infer(db, tree, len(columns))
        if case.get('gap'):
            assert actual == [True, True], f'known nullability gap changed: {actual}'
            return 'GAP'
        assert actual == case['nullable'], f"{actual} != {case['nullable']}"
    return 'PASS'


def native_environment(db):
    [[socket, port]] = db.execute("select current_setting('unix_socket_directories'),current_setting('port')")
    url = f"postgresql:///postgres?host={quote(socket, safe='')}&port={port}&connect_timeout=3"
    return dict(os.environ, DATABASE_URL=url, PGTZ='UTC')


def check_runtime(db, entry, cases):
    source = ''.join(query_definition(f'query_{index}', case) for index, case in enumerate(cases))
    code, output = compile_source(entry, db, source, '--check-only')
    assert code == 0, output
    for query, case in zip(queries(entry, source), cases, strict=True):
        params, _ = db.describe(query.sql, origins=True)
        expanded, _ = db.analyze(query.sql, params)
        db.describe(expanded, origins=True, parameter_oids=params)
        values = []
        for expression, _ in query.args:
            literal = re.fullmatch(r'(?:Sql\.(?:Integer|Uuid)\{)?("(?:\\.|[^"\\])*")\}?', expression)
            assert literal is not None, expression
            values.append(json.loads(literal[1]))
        actual = db.execute_prepared(values)
        assert actual == case['rows'], f"{case['name']}: {actual} != {case['rows']}"


def build_native(db, fixture, target, probe=None):
    entry = FIXTURES / fixture
    if probe:
        module = os.path.relpath(entry, target.parent)
        entry = target.parent / 'RunProbe.bend'
        entry.write_text(f'import Base\nimport {module} as Test\n\ndef main() -> IO(Unit):\n  Test.{probe}()\n')
    with bend_source(entry, lambda: nullcontext(db), {}) as lowered:
        result = subprocess.run(['bend', lowered, '-o', target], capture_output=True, text=True, timeout=120)
    assert result.returncode == 0, result.stdout + result.stderr


def check_native(db, target, expected):
    result = subprocess.run([target], env=native_environment(db), capture_output=True, text=True, timeout=30)
    assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines() == expected, result.stdout


def check_adapter(db, target):
    build_native(db, 'Adapter.bend', target)
    check_native(db, target, [
        'PASS 80000 PostgreSQL rows', 'PASS PostgreSQL batch rollback and subsequent query',
        'PASS 1 MiB bytea',
    ])


SESSION_CHECKS = {
    'transaction_probe': [
        'PASS dependent typed statements in one transaction',
        'PASS rollback reuses the same PostgreSQL backend',
    ],
    'preparation_probe': ['PASS server-prepared statement reused with new parameters'],
    'pipeline_probe': [
        'PASS typed pipeline returns heterogeneous results in order',
        'PASS failed pipeline drains, rolls back and reuses the same backend',
    ],
    'cancellation_probe': ['PASS active cancellation rolls back writes and leaves the pool usable'],
    'capacity_probe': ['PASS concurrent callers wait for the only pooled connection'],
}


SAVEPOINT_CHECKS = {
    'recovery_probe': 'PASS savepoint rolls back a failed SQL statement and preserves the outer transaction',
    'deep_probe': 'PASS nested savepoints isolate failures at three levels',
    'propagation_probe': 'PASS outer rollback includes previously released savepoints',
    'swallowed_probe': 'PASS a swallowed SQL error still rolls back its savepoint and returns failure',
    'nested_cancel_probe': 'PASS cancellation inside a savepoint rolls back the outer transaction and the pool recovers',
}


def check_savepoint(db, target, probe, expected):
    db.execute('truncate typed_sql_port_savepoints')
    build_native(db, 'Savepoints.bend', target, probe)
    check_native(db, target, [expected])


def check_sessions(db, target, probe, expected):
    build_native(db, 'Sessions.bend', target, probe)
    options = dict(env=native_environment(db), capture_output=True, text=True, timeout=7)
    if probe == 'cancellation_probe':
        sleeping = "select count(*) from pg_stat_activity where wait_event = 'PgSleep'"
        with ThreadPoolExecutor(max_workers=1) as worker:
            running = worker.submit(subprocess.run, [target], **options)
            while not running.done() and db.execute(sleeping) == [['0']]:
                time.sleep(0.02)
            observed = not running.done()
            result = running.result()
        assert result.returncode == 0, result.stdout + result.stderr
        assert observed, 'The query never became active before cancellation'
        assert db.execute(sleeping) == [['0']], 'The cancelled backend is still running the query'
    else:
        result = subprocess.run([target], **options)
        assert result.returncode == 0, result.stdout + result.stderr
    assert result.stdout.splitlines() == expected, result.stdout


def check_codecs(cli, build_db, target):
    [[build_oid]] = build_db.execute("select 'typed_sql_test_mood'::regtype::oid")
    with cli['build_database']() as runtime_db:
        runtime_db.execute('create table advance_catalog_oid (id integer)')
        runtime_db.execute((FIXTURES / 'schema.sql').read_text())
        [[runtime_oid]] = runtime_db.execute("select 'typed_sql_test_mood'::regtype::oid")
        assert runtime_oid != build_oid, 'Expected enum OIDs to differ across clusters'
        for probe, expected in (
            ('array_probe', 'PASS array values and NULL roundtrip'),
            ('enum_probe', 'PASS named enum array across databases'),
            ('affected_probe', 'PASS affected rows'),
        ):
            build_native(build_db, 'Codecs.bend', target, probe)
            check_native(runtime_db, target, [expected])


def verify_database_lifecycle(cli):
    ready = Barrier(2, timeout=15)

    def compile_schema(value):
        with cli['build_database']() as db:
            [[directory]] = db.execute('show data_directory')
            db.execute(f'create table isolated_schema (value int); insert into isolated_schema values ({value})')
            ready.wait()
            assert db.execute('select value from isolated_schema') == [[str(value)]]
        assert not Path(directory).exists(), directory
        return directory

    with ThreadPoolExecutor(max_workers=2) as pool:
        directories = list(pool.map(compile_schema, (1, 2)))
    assert len(set(directories)) == 2

    with cli['build_database']() as db:
        assert db.execute("select to_regclass('isolated_schema')") == [[None]]


def wait_until(predicate, message):
    deadline = time.monotonic() + 12
    while not predicate():
        assert time.monotonic() < deadline, message
        time.sleep(0.05)


def verify_owner_crash(cli):
    program = """
import runpy
import sys
import time
sys.path.insert(0, 'scripts')
cli = runpy.run_path('scripts/bwf')
with cli['build_database']() as db:
    print('private:' + db.execute('show data_directory')[0][0], flush=True)
    time.sleep(60)
"""
    owner = subprocess.Popen([sys.executable, '-u', '-c', program], cwd=ROOT,
                             stdout=subprocess.PIPE)
    try:
        ready, _, _ = select.select([owner.stdout], [], [], 15)
        assert ready, 'Compiler did not start a private database'
        for line in owner.stdout:
            if line.startswith(b'private:'):
                data = Path(line[len(b'private:'):].decode().strip())
                break
        else:
            raise AssertionError('Compiler exited before reporting its private database')
        assert data.is_dir()
        owner.kill()
        owner.wait(timeout=5)
        wait_until(lambda: not data.exists(), 'Compiler death leaked its build database')
    finally:
        if owner.poll() is None:
            owner.kill()
            owner.wait()
        owner.stdout.close()

    # A paused initdb stands in for a build whose parent disappears mid-initialization.
    with TemporaryDirectory(prefix='bwf-owner-') as directory:
        binaries = Path(directory)
        marker = binaries / 'db-directory'
        initdb = binaries / 'initdb'
        initdb.write_text('#!/bin/sh\nprintf "%s" "$2" > "$BWF_TEST_MARKER"\nexec sleep 30\n')
        initdb.chmod(0o700)
        with subprocess.Popen([sys.executable, ROOT / 'scripts/build_postgres.py', binaries],
                              stdin=subprocess.PIPE, start_new_session=True,
                              env=dict(os.environ, BWF_TEST_MARKER=str(marker))) as supervisor:
            wait_until(lambda: marker.is_file() and marker.stat().st_size > 0, 'initdb did not start')
            state = Path(marker.read_text()).parent
            assert state.is_dir()
            supervisor.stdin.close()
            assert supervisor.wait(timeout=12) == 0
            assert not state.exists(), 'Owner death leaked a partially initialized cluster'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require-parity', action='store_true', help='fail when a known gap remains')
    args = parser.parse_args()
    cli = runpy.run_path(str(ROOT / 'scripts/bwf'))
    totals = Counter()
    with TemporaryDirectory(prefix='bwf-ihp-') as directory, cli['build_database']() as db:
        entry = Path(directory).resolve() / 'Case.bend'
        db.execute("set time zone 'UTC'")
        db.execute((FIXTURES / 'schema.sql').read_text())
        for name, run in (
            ('compile', lambda case: compile_case(db, entry, case)),
            ('analysis', lambda case: analysis_case(db, case)),
            ('extra', lambda case: compile_case(db, entry, case)),
        ):
            for case in load(name):
                label = f"{name}:{case['line']} {case['name']}"
                try:
                    status = run(case)
                    totals[status] += 1
                    if status == 'GAP':
                        print(f"GAP {label} | {case['gap']}")
                except (AssertionError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
                    totals['FAIL'] += 1
                    print(f'FAIL {label}\n{error}')
        native = load('runtime')
        for start in range(0, len(native), 12):
            group = native[start:start + 12]
            try:
                check_runtime(db, entry, group)
                totals['PASS'] += len(group)
                print(f'PASS {len(group)} Bend compile and PostgreSQL runtime assertions')
            except (AssertionError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
                totals['FAIL'] += 1
                print(f"FAIL Bend compile and PostgreSQL runtime assertions from {group[0]['name']}\n{error}")
        try:
            check_adapter(db, entry.parent / 'adapter')
            totals['PASS'] += 3
            print('PASS native adapter: 80,000 rows, 1 MiB bytea and failed batch rollback')
        except (AssertionError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
            totals['FAIL'] += 1
            print(f'FAIL native adapter\n{error}')
        for probe, expected in SESSION_CHECKS.items():
            try:
                check_sessions(db, entry.parent / 'sessions', probe, expected)
                totals['PASS'] += len(expected)
                print('\n'.join(expected))
            except (AssertionError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
                totals['FAIL'] += 1
                print(f'FAIL native TypedSQL {probe}\n{error}')
        for probe, expected in SAVEPOINT_CHECKS.items():
            try:
                check_savepoint(db, entry.parent / 'savepoints', probe, expected)
                totals['PASS'] += 1
                print(expected)
            except (AssertionError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
                totals['FAIL'] += 1
                print(f'FAIL native TypedSQL {probe}\n{error}')
        try:
            check_codecs(cli, db, entry.parent / 'codecs')
            totals['PASS'] += 3
            print('PASS native codecs: nullable arrays, database-independent enum OIDs and affected rows')
        except (AssertionError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
            totals['FAIL'] += 1
            print(f'FAIL native codecs\n{error}')
    try:
        verify_database_lifecycle(cli)
        totals['PASS'] += 2
        print('PASS concurrent private build databases and fresh schema after cleanup')
    except (AssertionError, RuntimeError, ValueError) as error:
        totals['FAIL'] += 1
        print(f'FAIL build database lifecycle\n{error}')
    try:
        verify_owner_crash(cli)
        totals['PASS'] += 2
        print('PASS build database cleanup after compiler death and interrupted initialization')
    except (AssertionError, OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        totals['FAIL'] += 1
        print(f'FAIL crash cleanup\n{error}')
    outstanding = load('platform')
    for case in outstanding:
        status = 'ARCHITECTURE' if 'architecture' in case else 'GAP'
        totals[status] += 1
        print(f"{status} {case['source']} {case['name']} | {case.get('architecture') or case['gap']}")
    print(f"IHP TypedSQL port: {totals['PASS']} pass, {totals['GAP']} feature gaps, "
          f"{totals['ARCHITECTURE']} architecture-specific cases, {totals['FAIL']} failures")
    return int(bool(totals['FAIL'] or args.require_parity and totals['GAP']))


if __name__ == '__main__':
    raise SystemExit(main())
