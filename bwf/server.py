"""HTTP dispatch and PostgreSQL-backed invalidation streams."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import logging
import subprocess
from threading import Condition, Event, Thread

import psycopg


REFRESH = b"event: refresh\ndata: {}\n\n"
HEARTBEAT = b": keep-alive\n\n"


class Revisions:
    def __init__(self, tables):
        self.changed = Condition()
        self.clock = 0
        self.versions = dict.fromkeys(tables, 0)

    def advance(self, tables):
        with self.changed:
            self.clock += 1
            for table in tables:
                self.versions[table] = self.clock
            self.changed.notify_all()

    def snapshot(self, tables):
        with self.changed:
            return self.version(tables)

    def version(self, tables):
        return max(self.versions[table] for table in tables)

    def wait(self, tables, observed):
        with self.changed:
            self.changed.wait_for(lambda: self.version(tables) != observed, timeout=15)
            return self.version(tables)


def listen(database_url, tables, revisions, stop):
    while not stop.is_set():
        try:
            with psycopg.connect(
                database_url, autocommit=True, connect_timeout=3,
                application_name="bwf-refresh-listener",
            ) as conn:
                conn.execute("LISTEN bwf_refresh")
                # After LISTEN commits, fetch again to cover writes during downtime.
                revisions.advance(tables)
                while not stop.is_set():
                    for event in conn.notifies(timeout=1):
                        if event.payload in tables:
                            revisions.advance({event.payload})
        except psycopg.Error:
            logging.warning("PostgreSQL listener disconnected. Retrying.")
            stop.wait(1)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        path = self.path.partition("?")[0]
        if path in self.server.pages:
            self.send_html(self.server.pages[path])
        elif path in self.server.renderers:
            self.render(self.server.renderers[path])
        elif path in self.server.events:
            self.stream(self.server.events[path])
        else:
            self.send_error(404)

    def send_html(self, content):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def render(self, renderer):
        try:
            result = subprocess.run(
                [renderer], capture_output=True, check=True, timeout=5,
            )
        except (OSError, subprocess.SubprocessError):
            self.log_error("Bend renderer failed")
            self.send_error(503, "Fragment temporarily unavailable")
            return
        self.send_html(result.stdout)

    def stream(self, tables):
        revisions = self.server.revisions
        observed = revisions.snapshot(tables)
        self.close_connection = True
        self.connection.settimeout(10)
        try:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Accel-Buffering", "no")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(b"retry: 1000\n" + REFRESH)
            while True:
                current = revisions.wait(tables, observed)
                self.wfile.write(REFRESH if current != observed else HEARTBEAT)
                observed = current
        except (ConnectionError, TimeoutError):
            pass


def serve(project, database_url, port):
    pages = {url: path.read_bytes() for url, path in project.pages.items()}
    renderers = {route.path: project.executable(name) for name, route in project.routes.items()}
    events = {route.events: route.tables for route in project.routes.values() if route.events}
    for executable in renderers.values():
        if not executable.is_file():
            raise ValueError(f"missing {executable}. Run bwf build first.")

    stop = Event()
    tables = project.tables
    with ThreadingHTTPServer(("127.0.0.1", port), Handler) as server:
        server.pages = pages
        server.renderers = renderers
        server.events = events
        server.revisions = Revisions(tables)
        listener = None
        if tables:
            listener = Thread(
                target=listen, args=(database_url, tables, server.revisions, stop), daemon=True,
            )
            listener.start()
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            stop.set()
            if listener is not None:
                listener.join(timeout=4)
