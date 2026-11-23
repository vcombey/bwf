"""Build application artifacts using the project manifest and the reference database."""

from contextlib import nullcontext
import fcntl
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import psycopg

from . import template, typed_sql


RUNTIME = Path(__file__).with_name("runtime")


def build(project, database_url):
    project.generated.mkdir(exist_ok=True)
    with (project.generated / ".build.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        generate(project, database_url)
        if project.routes:
            compile_routes(project)


def generate(project, database_url):
    sources = {
        "bwf_html.bend": (RUNTIME / "html.bend").read_text(encoding="utf-8"),
        "bwf_postgres.bend": (RUNTIME / "postgres.bend").read_text(encoding="utf-8"),
    }
    for name, view in project.templates.items():
        try:
            sources[f"view_{name}.bend"] = template.module(
                view.source.read_text(encoding="utf-8"), view.arguments,
            )
        except ValueError as error:
            raise ValueError(f"{view.source}: {error}") from error
    connection = (
        psycopg.connect(database_url, client_encoding="UTF8", connect_timeout=3)
        if project.queries else nullcontext()
    )
    with connection as conn:
        for name, source in project.queries.items():
            statement = source.read_text(encoding="utf-8").strip()
            try:
                parameters, columns = typed_sql.describe(conn, statement)
            except ValueError as error:
                raise ValueError(f"{source}: {error}") from error
            sources[f"query_{name}.bend"] = typed_sql.bend_module(
                name, statement, parameters, columns,
            )
            sources[f"query_{name}.c"] = typed_sql.c_module(name, parameters, columns)
    with TemporaryDirectory(dir=project.generated) as staging:
        stage = Path(staging)
        for name, text in sources.items():
            (stage / name).write_text(text, encoding="utf-8")
        for name in sources:
            os.replace(stage / name, project.generated / name)
        for pattern in ("query_*.bend", "query_*.c", "view_*.bend"):
            for stale in project.generated.glob(pattern):
                if stale.name not in sources:
                    stale.unlink()


def compile_routes(project):
    pg_include = subprocess.check_output(["pg_config", "--includedir"], text=True).strip()
    bend = os.environ.get("BEND", "bend")
    cc = os.environ.get("CC", "cc")
    with TemporaryDirectory(dir=project.generated) as staging:
        stage = Path(staging)
        for name, route in project.routes.items():
            c_file = stage / f"{name}.c"
            subprocess.run([bend, route.source, "-o", c_file], check=True, cwd=project.root)
            subprocess.run(
                [cc, "-O2", c_file, "-I", RUNTIME, "-I", pg_include, "-lpq",
                 "-lm", "-pthread", "-o", stage / name],
                check=True,
            )
        (project.generated / "bin").mkdir(exist_ok=True)
        for name in project.routes:
            os.replace(stage / name, project.executable(name))
