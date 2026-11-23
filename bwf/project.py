"""Application configuration shared by the compiler and HTTP runtime."""

from dataclasses import dataclass
from pathlib import Path
import re
import tomllib


IDENTIFIER = re.compile(r"[a-z][a-z0-9_]*")
PATH = re.compile(r"/(?:[a-zA-Z0-9_-]+(?:/[a-zA-Z0-9_-]+)*)?")
TABLE = re.compile(r"[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*")


@dataclass(frozen=True)
class Template:
    source: Path
    arguments: tuple[str, ...]


@dataclass(frozen=True)
class Route:
    path: str
    source: Path
    events: str | None
    tables: frozenset[str]


def named_table(value, pattern, label):
    if not isinstance(value, dict) or any(not pattern.fullmatch(k) for k in value):
        raise ValueError(f"invalid {label} table")
    return value


def string_list(value, pattern, label):
    if not isinstance(value, list) or any(
        not isinstance(item, str) or not pattern.fullmatch(item) for item in value
    ):
        raise ValueError(f"invalid {label}")
    if len(set(value)) != len(value):
        raise ValueError(f"duplicate entry in {label}")
    return tuple(value)


@dataclass(frozen=True)
class Project:
    root: Path
    queries: dict[str, Path]
    templates: dict[str, Template]
    pages: dict[str, Path]
    routes: dict[str, Route]

    @property
    def generated(self):
        return self.root / "generated"

    def executable(self, name):
        return self.generated / "bin" / name

    @property
    def tables(self):
        return frozenset(table for route in self.routes.values() for table in route.tables)


def load_project(root):
    root = root.resolve()
    with (root / "bwf.toml").open("rb") as config:
        doc = tomllib.load(config)

    def source(value):
        if not isinstance(value, str) or not value:
            raise ValueError("expected a source file path")
        path = (root / value).resolve()
        if not path.is_relative_to(root) or not path.is_file():
            raise ValueError(f"expected an existing file within the project: {value}")
        return path

    queries = {
        name: source(file)
        for name, file in named_table(doc.get("queries", {}), IDENTIFIER, "queries").items()
    }
    templates = {}
    for name, spec in named_table(doc.get("views", {}), IDENTIFIER, "views").items():
        if not isinstance(spec, dict) or not {"source", "args"} <= spec.keys():
            raise ValueError(f"view {name} needs source and args")
        args = string_list(spec["args"], IDENTIFIER, f"view {name} arguments")
        templates[name] = Template(source(spec["source"]), args)

    pages = {
        path: source(file)
        for path, file in named_table(doc.get("pages", {}), PATH, "pages").items()
    }
    paths = set(pages)

    def register(path):
        if not isinstance(path, str) or not PATH.fullmatch(path) or path in paths:
            raise ValueError(f"invalid or duplicate HTTP path: {path!r}")
        paths.add(path)

    routes = {}
    for name, spec in named_table(doc.get("routes", {}), IDENTIFIER, "routes").items():
        if not isinstance(spec, dict) or not {"source", "path"} <= spec.keys():
            raise ValueError(f"route {name} needs source and path")
        register(spec["path"])
        events = spec.get("events")
        tables = frozenset(string_list(spec.get("tables", []), TABLE, f"route {name} tables"))
        if (events is not None) != bool(tables):
            raise ValueError(f"route {name} needs both events and tables for auto-refresh")
        if events is not None:
            register(events)
        routes[name] = Route(spec["path"], source(spec["source"]), events, tables)
    if not routes and not pages:
        raise ValueError("declare at least one page or route in bwf.toml")
    return Project(root, queries, templates, pages, routes)
