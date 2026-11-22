"""Local HTTP and SSE adapter for the compiled Bend notes example."""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import logging
import os
from pathlib import Path
import subprocess
from threading import Condition, Event, Thread

import psycopg


# Tables read by the notes fragment. The browser only receives an invalidation.
NOTES_TABLES = frozenset({"public.notes"})
REFRESH = b"event: refresh\ndata: {}\n\n"
HEARTBEAT = b": keep-alive\n\n"


class Revisions:
    def __init__(self):
        self.changed = Condition()
        self.current = 0

    def advance(self):
        with self.changed:
            self.current += 1
            self.changed.notify_all()

    def snapshot(self):
        with self.changed:
            return self.current

    def wait(self, observed):
        with self.changed:
            self.changed.wait_for(lambda: self.current != observed, timeout=15)
            return self.current


def listen(database_url, revisions, stop):
    while not stop.is_set():
        try:
            with psycopg.connect(
                database_url, autocommit=True, connect_timeout=3,
                application_name="bwf-notes-listener",
            ) as conn:
                conn.execute("LISTEN bwf_refresh")
                # After LISTEN commits, fetch again to cover writes during downtime.
                revisions.advance()
                while not stop.is_set():
                    for event in conn.notifies(timeout=1):
                        if event.payload in NOTES_TABLES:
                            revisions.advance()
        except psycopg.Error:
            logging.warning("PostgreSQL listener disconnected. Retrying.")
            stop.wait(1)


class NotesHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        path = self.path.partition("?")[0]
        if path == "/":
            self.send_html(self.server.page)
        elif path == "/fragments/notes":
            self.render_notes()
        elif path == "/events/notes":
            self.stream_notes()
        else:
            self.send_error(404)

    def send_html(self, content):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def render_notes(self):
        try:
            result = subprocess.run(
                [self.server.renderer], capture_output=True, check=True, timeout=5,
            )
        except (OSError, subprocess.SubprocessError):
            self.log_error("Bend renderer failed")
            self.send_error(503, "Notes temporarily unavailable")
            return
        self.send_html(result.stdout)

    def stream_notes(self):
        revisions = self.server.revisions
        observed = revisions.snapshot()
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
                current = revisions.wait(observed)
                self.wfile.write(REFRESH if current != observed else HEARTBEAT)
                observed = current
        except (ConnectionError, TimeoutError):
            pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("renderer", type=Path, help="compiled Bend notes executable")
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        parser.error("DATABASE_URL is required")
    renderer = args.renderer.resolve()
    if not renderer.is_file() or not os.access(renderer, os.X_OK):
        parser.error(f"renderer is not executable: {renderer}")

    stop = Event()
    with ThreadingHTTPServer(("127.0.0.1", args.port), NotesHandler) as server:
        server.page = Path(__file__).with_name("index.html").read_bytes()
        server.renderer = renderer
        server.revisions = Revisions()
        listener = Thread(
            target=listen, args=(database_url, server.revisions, stop), daemon=True,
        )
        listener.start()
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            stop.set()
            listener.join(timeout=4)


if __name__ == "__main__":
    main()
