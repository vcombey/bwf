"""Own a disposable PostgreSQL cluster until the compiler's lifetime pipe closes."""
import os
from pathlib import Path
import select
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory
import time


def parent_gone(timeout=0.05):
    return bool(select.select([sys.stdin], [], [], timeout)[0])


def stop_owned(process, graceful, *, group=False):
    if process.poll() is None:
        def send(reason):
            try:
                if group:
                    os.killpg(process.pid, reason)
                else:
                    process.send_signal(reason)
            except ProcessLookupError:
                pass

        send(graceful)
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            send(signal.SIGKILL)
            process.wait()


def main(binaries):
    with TemporaryDirectory(prefix='bwf-sql-', dir='/tmp') as directory:
        state = Path(directory)
        data = state / 'postgres'
        log = state / 'postgres.log'
        with log.open('w') as output:
            init = subprocess.Popen(
                [binaries / 'initdb', '-D', data, '--no-locale', '--encoding=UTF8',
                 '--auth-local=trust', '--auth-host=reject'],
                stdin=subprocess.DEVNULL, stdout=output, stderr=output, start_new_session=True,
            )
            try:
                deadline = time.monotonic() + 60
                while init.poll() is None:
                    if parent_gone():
                        return
                    if time.monotonic() >= deadline:
                        raise RuntimeError('Timed out initializing the build database')
                if init.returncode:
                    raise RuntimeError('Could not initialize the build database')
                if parent_gone(0):
                    return
            finally:
                stop_owned(init, signal.SIGTERM, group=True)

            server = subprocess.Popen(
                [binaries / 'postgres', '-D', data, '-k', state, '-p', '55492', '-h', ''],
                stdin=subprocess.DEVNULL, stdout=output, stderr=output,
            )
            try:
                deadline = time.monotonic() + 30
                while not parent_gone():
                    if server.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError('Could not start the build database')
                    if not (state / '.s.PGSQL.55492').exists():
                        continue
                    ready = subprocess.run([binaries / 'pg_isready', '-q', '-h', state, '-p', '55492', '-t', '1'],
                                           stdin=subprocess.DEVNULL, stderr=output).returncode
                    if ready == 0:
                        print(state, flush=True)
                        sys.stdin.read()
                        return
            finally:
                # The worker signals only children it started and still owns.
                stop_owned(server, signal.SIGINT)


if __name__ == '__main__':
    try:
        main(Path(sys.argv[1]))
    except (OSError, RuntimeError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
