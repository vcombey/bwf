"""Command-line entry point for BWF applications."""

import argparse
import os
from pathlib import Path
import subprocess

import psycopg

from .compiler import build
from .project import load_project
from .refresh import install
from .server import serve


def main():
    parser = argparse.ArgumentParser(prog="bwf")
    commands = parser.add_subparsers(dest="command", required=True)
    descriptions = {
        "build": "check SQL and HTML and compile Bend handlers",
        "refresh-install": "install PostgreSQL triggers for registered live routes",
        "serve": "serve a built app on localhost",
    }
    for name, description in descriptions.items():
        command = commands.add_parser(name, help=description)
        command.add_argument("app", nargs="?", type=Path, default=Path.cwd())
        if name == "serve":
            command.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    try:
        project = load_project(args.app)
        database_url = os.environ.get("DATABASE_URL")
        needs_database = (
            project.queries if args.command == "build"
            else project.tables or (args.command == "serve" and project.queries)
        )
        if needs_database and not database_url:
            raise ValueError("DATABASE_URL is required")
        if args.command == "build":
            build(project, database_url)
        elif args.command == "refresh-install":
            install(project, database_url)
        else:
            serve(project, database_url, args.port)
    except (OSError, ValueError, subprocess.SubprocessError, psycopg.Error) as error:
        parser.exit(1, f"bwf: {error}\n")


if __name__ == "__main__":
    main()
