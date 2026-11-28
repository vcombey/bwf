#!/usr/bin/env python3
"""Exercise native framing using actual sockets, including fragmented Unicode."""
import concurrent.futures
import socket
import subprocess
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def exchange(parts):
    with socket.create_connection(('127.0.0.1', 18087), timeout=3) as sock:
        for part in parts:
            sock.sendall(part)
            time.sleep(.005)
        received = b''
        while chunk := sock.recv(65536):
            received += chunk
        return received

def main():
    server = subprocess.Popen([str(ROOT / 'build/server')], stdout=subprocess.PIPE)
    try:
        assert server.stdout.readline().strip() == b'Bwf listening'
        response = exchange([b'GET / HTTP/1.1\r\nHost: localhost\r\n\r\n'])
        assert response.startswith(b'HTTP/1.1 200 '), response
        assert response.endswith('Bonjour é😀'.encode()), response
        head = exchange([b'HEAD / HTTP/1.1\r\nHost: localhost\r\n\r\n'])
        assert head.endswith(b'\r\n\r\n') and b'Content-Length: 14\r\n' in head, head
        for headers, status in [
            (b'Content-Length: 1\r\nContent-Length: 1\r\n', 400),
            (b'Transfer-Encoding: chunked\r\n', 400),
            (b'Content-Length: -1\r\n', 400),
            (b'Content-Length: 99999999999999999999999\r\n', 413),
        ]:
            result = exchange([b'POST / HTTP/1.1\r\nHost: localhost\r\n'+headers+b'\r\n'])
            assert result.startswith(f'HTTP/1.1 {status} '.encode()), result
        fragmented = exchange([b'POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 4\r\n\r\n\xf0', b'\x9f\x98', b'\x80'])
        assert fragmented.startswith(b'HTTP/1.1 200 '), fragmented
        bad_utf8 = exchange([b'POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 2\r\n\r\n\xc0\xaf'])
        assert bad_utf8.startswith(b'HTTP/1.1 400 '), bad_utf8
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            results = list(pool.map(lambda _: exchange([b'GET / HTTP/1.1\r\nHost: localhost\r\n\r\n']), range(24)))
        assert all(r.startswith(b'HTTP/1.1 200 ') for r in results)
        print('PASS native HTTP: GET, HEAD, framing, limits, fragmented UTF-8, 24 concurrent clients')
    finally:
        server.terminate()
        server.wait(timeout=10)

if __name__ == '__main__':
    main()
