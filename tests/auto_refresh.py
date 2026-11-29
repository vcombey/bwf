"""Verify server-side render subscriptions using an independent RFC 6455 client."""
from contextlib import ExitStack
from html.parser import HTMLParser
import os
import subprocess
import sys
from tempfile import TemporaryFile
import time
from urllib.request import urlopen
from uuid import uuid4

from websockets.exceptions import InvalidStatus
from websockets.sync.client import connect

from app_smoke import ROOT, free_port
sys.path.insert(0, str(ROOT / 'scripts'))
from postgres import Database, literal


class Snapshots(HTMLParser):
    def __init__(self, html):
        super().__init__()
        self.hashes = {}
        self.feed(html)

    def handle_starttag(self, tag, attrs):
        node = dict(attrs)
        if 'data-bwf-snapshot' in node:
            self.hashes[node.get('id') or node.get('name')] = node['data-bwf-snapshot']


def wait_for(probe, message):
    end = time.monotonic() + 10
    while not probe():
        if time.monotonic() > end:
            raise AssertionError(message)
        time.sleep(.03)


def quiet(socket):
    try:
        frame = socket.recv(timeout=.25)
    except TimeoutError:
        return
    raise AssertionError(f'Unexpected HTML push: {frame[:120]}')


def main():
    port = free_port()
    origin = f'http://127.0.0.1:{port}'
    ws = f'ws://127.0.0.1:{port}'
    slug = uuid4().hex
    anchor = slug + '-anchor'
    conditional = '/conditional?slug=' + slug
    with Database() as db, TemporaryFile() as log, ExitStack() as stack:
        server = subprocess.Popen([ROOT/'build/test-live-views'], stdout=log, cwd=ROOT,
                                  env={**os.environ, 'BWF_TEST_PORT': str(port)})
        def shutdown():
            server.terminate()
            server.wait(timeout=10)
        stack.callback(shutdown)
        def output():
            return os.pread(log.fileno(), 1024*1024, 0).decode()
        wait_for(lambda: 'Bwf listening' in output(), 'fixture did not listen')
        db.execute(f"insert into users(id,email,password_hash) values ({literal(slug)}, {literal(slug+'@test.invalid')}, 'fixture')")
        stack.callback(db.execute, f'delete from users where id={literal(slug)}')
        def insert_article(key):
            db.execute(f"insert into articles(id,slug,author_id,title,body) values "
                       f"({literal(key)},{literal(key)},{literal(slug)},'Live','Text')")
        insert_article(anchor)
        def snapshot(path):
            with urlopen(origin+path, timeout=5) as response:
                return Snapshots(response.read().decode()).hashes
        def open_socket(caller=origin):
            return connect(ws+'/_bwf/live', origin=caller, subprotocols=['bwf2'], compression=None,
                           open_timeout=5, close_timeout=2, proxy=None)

        def subscribe(socket, key, path, mode, target, baseline='-'):
            command = '\n'.join(['+'+key, baseline, mode, target, path])
            socket.send([command[:3], command[3:]])  # RFC 6455 continuation frames.

        def receive(socket, *expected):
            results = {}
            for _ in expected:
                key, status, html = socket.recv(timeout=5).split('\n', 2)
                assert key in expected and key not in results, (expected, key)
                results[key] = (status, html)
            return results

        try:
            with open_socket('https://other.invalid'):
                raise AssertionError('cross-origin connection accepted')
        except InvalidStatus as error:
            assert error.response.status_code == 403

        initial = snapshot('/')
        live = stack.enter_context(open_socket())
        subscribe(live, '1', '/comments', 'inner', 'comments', initial['bwf-refresh-contents'])
        subscribe(live, '2', '/articles', 'outer', 'articles', initial['articles'])
        subscribe(live, '3', conditional, 'outer', 'conditional', snapshot(conditional)['conditional'])
        subscribe(live, '4', '/missing', 'outer', 'missing')
        assert receive(live, '4')['4'] == ('gone', '')
        wait_for(lambda: db.execute("select 1 from pg_stat_activity where query='LISTEN bwf_table_changed'"),
                 'database listener did not start')
        quiet(live)
        def renders(name):
            return output().count('render '+name+'\n')
        counts = [renders(name) for name in ('comments', 'articles', 'conditional')]

        db.execute('begin')
        db.execute("update articles set body=body where false")
        db.execute('rollback')
        quiet(live)
        assert counts == [renders(name) for name in ('comments','articles','conditional')]

        db.execute("update article_comments set body=body where false")
        wait_for(lambda: renders('comments') > counts[0], 'tracked table did not wake its action')
        quiet(live)  # A render ran, but its HTML is byte-for-byte identical.
        assert counts[1:] == [renders('articles'), renders('conditional')]

        insert_article(slug)
        updates = receive(live, '2', '3')
        assert 'data-bwf-refresh="outer"' in updates['2'][1]
        enabled = updates['3'][1]
        assert '>off<' not in enabled
        previous = renders('articles')
        db.execute(f"insert into article_comments(article_id,author_id,body) values ({literal(anchor)},{literal(slug)},'Live')")
        updates = receive(live, '1', '3')
        assert 'bwf-refresh-contents' in updates['1'][1]
        assert updates['3'][1] != enabled
        assert renders('articles') == previous
        db.execute(f'delete from articles where id={literal(slug)}')
        assert '>off<' in receive(live, '2', '3')['3'][1]
        previous = renders('conditional')
        db.execute("update article_comments set body=body where false")
        quiet(live)
        assert renders('conditional') == previous

        live.send('-1')
        # An addressed response on the same socket confirms the unsubscribe was processed.
        subscribe(live, '5', '/articles', 'outer', 'articles')
        assert 'data-bwf-refresh' in receive(live, '5')['5'][1]
        db.execute(f"insert into article_comments(article_id,author_id,body) values ({literal(anchor)},{literal(slug)},'Offline')")
        quiet(live)
        live.close()
        with open_socket() as resumed:
            subscribe(resumed, '6', '/comments', 'inner', 'comments', initial['bwf-refresh-contents'])
            subscribe(resumed, '7', '/articles', 'outer', 'articles', '-')
            assert 'bwf-refresh-contents' in receive(resumed, '6', '7')['6'][1]
    print('PASS one WebSocket, addressed HTML, per-scope errors and removal, rollback, dynamic reads and reconnect')


if __name__ == '__main__':
    main()
