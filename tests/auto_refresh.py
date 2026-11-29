"""Check native LISTEN/SSE delivery on the migrated test database."""
from contextlib import ExitStack, contextmanager
from http.client import HTTPConnection
from pathlib import Path
import sys

from app_smoke import PORT, running_app

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from postgres import Database


@contextmanager
def events():
    connection = HTTPConnection('127.0.0.1', PORT, timeout=10)
    try:
        connection.request('GET', '/_bwf/auto-refresh')
        with connection.getresponse() as response:
            assert response.status == 200 and response.getheader('Content-Type') == 'text/event-stream'
            yield response
    finally:
        connection.close()


def next_event(response):
    kind = ''
    data = ''
    while True:
        line = response.readline(1024)
        if not line:
            raise AssertionError('SSE stream closed')
        line = line.decode().rstrip('\r\n')
        if not line and kind:
            return kind, data
        if line.startswith('event: '):
            kind = line[7:]
        if line.startswith('data: '):
            data = line[6:]


def main():
    with running_app(), Database() as db, ExitStack() as stack:
        streams = [stack.enter_context(events()) for _ in range(2)]
        for stream in streams:
            assert next_event(stream) == ('sync', '{}')
        db.execute('BEGIN')
        db.execute('UPDATE article_comments SET body = body WHERE false')
        db.execute('ROLLBACK')
        db.execute('BEGIN')
        db.execute('UPDATE article_favorites SET user_id = user_id WHERE false')
        db.execute('COMMIT')
        for stream in streams:
            assert next_event(stream) == ('change', 'favorites'), 'Rolled back change or lost fan-out'
        db.execute('SELECT pg_notify(\'bwf_auto_refresh\', E\'not\\na-topic\')')
        db.execute('UPDATE articles SET title = title WHERE false')
        for stream in streams:
            assert next_event(stream) == ('change', 'articles')
    print('PASS PostgreSQL commit/rollback, SSE fan-out and topic framing')


if __name__ == '__main__':
    main()
