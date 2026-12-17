"""Black-box CLI tests. Pass a release archive to test without a source checkout."""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import pty
import select
import signal
import socket
import subprocess
import sys
import tempfile
import time
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]

def invoke(cwd, *args, ok=True, **extra):
    result = subprocess.run([cli, *args], cwd=cwd, env=dict(env, **extra), timeout=120,
                            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert (result.returncode == 0) == ok, (args, result.stdout[-2000:])
    return result.stdout

class Output:
    def __init__(self, fd):
        self.fd, self.pending = fd, b''

    def until(self, pattern, timeout=60):
        deadline = time.monotonic() + timeout
        while True:
            # A pipe can split a JSON event anywhere and coalesce later events.
            start = self.pending.find(pattern.encode())
            if start >= 0:
                end = self.pending.find(b'\n', start)
                if end >= 0:
                    lines, self.pending = self.pending[:end+1], self.pending[end+1:]
                    return lines.decode()
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([self.fd], [], [], remaining)[0]:
                raise AssertionError((pattern, self.pending[-1800:]))
            block = os.read(self.fd, 8192)
            if not block:
                raise AssertionError(('server stopped', self.pending[-1800:]))
            self.pending += block

@contextmanager
def dev(project, *args, terminal=False, **extra):
    read, write = pty.openpty() if terminal else os.pipe()
    child = subprocess.Popen([cli, 'dev', *args], cwd=project, env=dict(env, **extra),
                             stdout=write, stderr=write, start_new_session=True)
    os.close(write)
    try:
        yield Output(read)
    finally:
        if child.poll() is None:
            os.killpg(child.pid, signal.SIGTERM)
        child.wait(timeout=10)
        os.close(read)

def listening(log):
    lines = log.until('server.listening')
    return next(json.loads(line)['server.port'] for line in lines.splitlines() if 'server.listening' in line)

def check_page(port, expected):
    with urlopen(f'http://127.0.0.1:{port}/', timeout=6) as response:
        assert expected in response.read().decode(), expected

def formatting(project):
    assert 'bwf fmt' in invoke(project, '--help')
    with tempfile.TemporaryDirectory(dir=project) as folder:
        root = Path(folder)
        file = root/'Mixed.bend'
        original = '''import Base
# 🐱 BwfFormatRegion0_
def page(x:String,y:String)->Html.Html:
    <><div   title = "{x}" href={url("/")} disabled><p>Hello {x} <b>{y}</b> !</p><br/></div><span>{@user(x)}</span></>

def rows()->String:
    sql(db) as Schema.User """select a,b from users where id=${ find(User{x, "}"}) }::bigint and name='$1'"""
'''.replace('\n', '\r\n').encode()
        file.write_bytes(original)
        (root/'Gen').mkdir()
        generated = root/'Gen'/'Types.bend'
        generated.write_bytes(original)
        assert 'Mixed.bend' in invoke(root, 'fmt', '--check', '.', ok=False)
        assert file.read_bytes() == original
        with tempfile.TemporaryDirectory(dir=root) as bad:
            (Path(bad)/'broken.bend').write_text('def broken():\n  <div>')
            invoke(root, 'fmt', '.', ok=False)
            assert file.read_bytes() == original
        invoke(root, 'fmt', '.')
        output = file.read_text()
        assert 'def page(x: String, y: String) -> Html.Html:\n  <>\n    <div' in output
        assert 'title="{x}" href={url("/")} disabled>' in output
        assert '<p>Hello {x} <b>{y}</b> !</p>' in output and '<span>{@user(x)}</span>' in output
        assert 'sql(db) as Schema.User """\n    select a, b from users where' in output
        assert '''id = ${ find(User{x, "}"}) }::bigint''' in output and "name = '$1'" in output
        assert b'\n' not in file.read_bytes().replace(b'\r\n', b'')
        assert '$000' not in output
        assert generated.read_bytes() == original
        long_query = root/'Long.bend'
        long_query.write_text('''def query():
  sql """SELECT name, email FROM users WHERE username = ${account.username} AND verified = TRUE ORDER BY name LIMIT 1"""
''')
        invoke(root, 'fmt', 'Long.bend')
        assert 'SELECT name, email\n    FROM users\n    WHERE username = ${account.username} AND verified = TRUE' in long_query.read_text()
        invoke(root, 'fmt', '--check', '.')
    invoke(project/'routes', 'fmt')
    invoke(project, 'fmt', '--check')
    print('PASS offline Bend, HTML and PostgreSQL formatting', flush=True)

def exercise(tmp):
    assert 'No BWF project' in invoke(tmp, 'dev', ok=False)
    for name in ('one', 'two'):
        assert 'bwf dev' in invoke(tmp, 'new', name)
    one, two = tmp/'one', tmp/'two'
    assert 'BWF' in invoke(one/'routes','--version')
    assert 'PostgreSQL   not required' in invoke(one,'doctor')
    formatting(one)
    before = (one/'.bwf-project').read_bytes()
    current = before.decode().split('version=')[1].splitlines()[0]
    route = one/'routes/get.bend'
    original = route.read_text()
    old_route = original.replace('../Gen/Types.bend as Gen','../Gen.bend as MyTypes').replace('Gen.Home','MyTypes.Home')
    old = one/'Gen.bend'
    ignore = one/'.gitignore'
    rules = ignore.read_text()
    (one/'.bwf-project').write_text(before.decode().replace('version='+current,'version=0.1.6.0'))
    ignore.write_text(rules + '/Gen.bend\n')
    route.write_text(old_route)
    old.write_text('# Generated by Bwf\nimport Base\n')
    assert 'Delete Gen.bend' in invoke(one,'upgrade',current)
    assert old.exists() and route.read_text() == old_route and ignore.read_text() == rules + '/Gen.bend\n'
    invoke(one,'upgrade',current,'--apply')
    assert not old.exists() and ignore.read_text() == rules
    assert route.read_text() == old_route.replace('../Gen.bend','../Gen/Types.bend')
    invoke(one,'check')
    assert not old.exists() and (one/'Gen/Types.bend').is_file()
    assert 'import ./Types.bend as Api' in (one/'Gen/Routes.bend').read_text()
    assert 'Already on' in invoke(one,'upgrade',current)
    route.write_text(original)
    missing = before.decode().split('version=')[1].splitlines()[0].rsplit('.', 1)[0] + '.9999'
    assert 'Preview only' in invoke(one, 'upgrade', missing)
    assert (one/'.bwf-project').read_bytes() == before
    if cli == 'bwf':
        (one/'.bwf-project').write_text(f'version={missing}\n')
        assert 'Offline' in invoke(one, '--version', ok=False)
        (one/'.bwf-project').write_bytes(before)
    # Unversioned starter. Preview must leave the old files byte-identical.
    main, layout = one/'main.bend', one/'routes/layout.bend'
    (one/'.bwf-project').write_text('database=optional\n')
    original = main.read_text()
    legacy = original.replace('bend-web-framework@0.1.2.0/Controller.bend','Bwf.Controller')
    document = layout.read_text()
    old_document = document.replace('bend-web-framework@0.1.2.0/Html.bend','Bwf.Html').replace('{@Htmx.assets()}', '{Htmx.assets()}')
    layout.write_text(old_document)
    main.write_text(legacy)
    assert 'migrate-project' in invoke(one, 'dev', ok=False)
    assert 'Preview only' in invoke(one,'migrate-project')
    assert main.read_text() == legacy and layout.read_text() == old_document
    invoke(one, 'migrate-project', '--apply')
    assert main.read_text() == original and layout.read_text() == document
    invoke(one,'check')
    assert 'PASS layout' in invoke(one,'test')
    invoke(one,'build','--target','js')
    invoke(one,'static')
    assert (one/'build/site/index.html').is_file()
    print('PASS doctor, upgrade preview, migration, check, test, JS build and static export',flush=True)
    for invalid in ('0', '65536', '-1', 'abc', ''):
        assert '65535' in invoke(one, 'dev', '--port', invalid, ok=False)
    with socket.socket() as occupied:
        # Match the watcher so a previous run's TIME_WAIT connections do
        # not prevent the fixture from actually listening on the default port.
        occupied.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            occupied.bind(('127.0.0.1', 18088))
            occupied.listen()
        except OSError as error:
            import errno
            if error.errno != errno.EADDRINUSE:
                raise
        with dev(one/'routes', '--json') as first, dev(two) as second:
            port, other = listening(first), listening(second)
            assert port != other and min(port, other) > 18088, (port, other)
            check_page(port, 'one')
            check_page(other, 'two')
            assert 'already in use' in invoke(one,'dev','--port',str(port),ok=False)
            assert 'already in use' in invoke(one,'dev',BWF_PORT=str(port),ok=False)
            route = one/'routes/get.bend'
            source = route.read_text()
            route.write_text(source + '\ndef broken(\n')
            first.until('compilation failed')
            check_page(port, 'one')
            route.write_text(source.replace('<h1>one', '<h1>reloaded'))
            assert listening(first) == port
            check_page(port, 'reloaded')
            check_page(other, 'two')
    # Another concurrently running suite can claim either former automatic port.
    with dev(two, '--no-typecheck-cache') as stock:
        check_page(listening(stock),'two')
    with socket.socket() as candidate:
        candidate.bind(('127.0.0.1',0))
        port = candidate.getsockname()[1]
    with dev(one, '--port='+str(port), terminal=True, BWF_PORT=str(other)) as tty:
        log = tty.until('http://127.0.0.1:')
        assert 'Ready in' in log and str(port) in log and 'Bwf typecheck:' not in log, log
        check_page(port,'reloaded')
        assert '200' in tty.until('200')
    print('PASS simultaneous dev, strict ports, reload, recovery, interactive terminal', flush=True)
    if '--native' in sys.argv:
        with dev(two,'--target','native','--port',str(port)) as native:
            assert listening(native) == port
            check_page(port, 'two')
        invoke(two, 'build')
        bad = subprocess.run([two/'build/app'], cwd=two, env=dict(env, BWF_PORT='70000'),
                             text=True,capture_output=True,timeout=10)
        assert bad.returncode and '65535' in bad.stdout + bad.stderr
        with subprocess.Popen([two/'build/app'],cwd=two,env=dict(env,BWF_PORT=str(port)),
                              stdout=subprocess.PIPE,stderr=subprocess.STDOUT) as direct:
            try:
                assert listening(Output(direct.stdout.fileno())) == port
                check_page(port, 'two')
            finally:
                direct.terminate()
        print('PASS native listener and standalone binary',flush=True)

if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='bwf-cli-') as folder:
        tmp = Path(folder)
        env = {k:v for k,v in os.environ.items() if not k.startswith(('BWF_', 'BEND_'))}
        env.update(HOME=folder, BEND_HUB='http://127.0.0.1:1', BWF_OFFLINE='1')
        cli = ROOT/'scripts/bwf'
        if len(sys.argv)>1 and not sys.argv[1].startswith('-'):
            archive = Path(sys.argv[1]).resolve()
            version = (archive.parent/'cli-version').read_text().strip()
            bindir = tmp/'.local/bin'
            env.update(PATH=f'{bindir}:/usr/bin:/bin')
            bad = tmp/archive.name
            bad.write_bytes(b'invalid archive')
            bad.with_suffix('.gz.sha256').write_text('0'*64)
            refused = subprocess.run([ROOT/'scripts/install','--archive',bad,version],env=env,cwd=tmp,
                                     capture_output=True,text=True)
            assert refused.returncode and 'Checksum mismatch' in refused.stderr and not (bindir/'bwf').exists()
            subprocess.run([ROOT/'scripts/install','--archive',archive,version],env=env,check=True,cwd=tmp)
            cli = 'bwf'
            for tool in ('node','npm','clang','cc','bun','git','curl'):
                path = bindir/tool
                path.write_text('#!/bin/sh\necho Unexpected system tool: '+tool+' >&2\nexit 99\n')
                path.chmod(0o755)
        else:
            env.update(BEND_LIB=str(ROOT/'.bwf/bend-lib'))
        exercise(tmp)
