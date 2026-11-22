"""Generate a Bend query contract and view for the notes prototype."""

import argparse
from html.parser import HTMLParser
import os
from pathlib import Path
import re
import sys

import psycopg
from psycopg.pq import ExecStatus


TYPES = {16: "Bool", 25: "String", 1043: "String"}
IDENTIFIER = re.compile(r"[a-z][a-z0-9_]*")
HOLE = re.compile(r"\{([a-z][a-z0-9_]*)\}")
TAGS = {"article", "div", "h1", "h2", "p", "section", "span", "ul", "li"}


def bend_string(value):
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    escaped = escaped.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
    return f'"{escaped}"'


def bend_type(oid):
    if oid not in TYPES:
        raise ValueError(f"unsupported PostgreSQL type OID {oid}")
    return TYPES[oid]


def query_module(connection, sql):
    name = b"bwf_notes"
    result = connection.pgconn.prepare(name, sql.encode("utf-8"))
    if result.status != ExecStatus.COMMAND_OK:
        raise ValueError(result.error_message.decode("utf-8").strip())
    result = connection.pgconn.describe_prepared(name)
    if result.status != ExecStatus.COMMAND_OK:
        raise ValueError(result.error_message.decode("utf-8").strip())
    parameters = [bend_type(result.param_type(i)) for i in range(result.nparams)]
    columns = {}
    for i in range(result.nfields):
        field = result.fname(i).decode("utf-8")
        # Prefix column aliases at the Bend boundary to avoid language keywords.
        if not IDENTIFIER.fullmatch(field) or field in columns:
            raise ValueError(f"expected a unique lower-case alias, got {field!r}")
        columns[field] = bend_type(result.ftype(i))
    if not columns:
        raise ValueError("expected a row-returning query")
    params = ", ".join(f"arg{i}: {t}" for i, t in enumerate(parameters, 1))
    fields = ", ".join(f"col_{n}: Maybe<&2, {t}>" for n, t in columns.items())
    return (
        "import Base\n\n"
        f"type Params is Data:\n  Params{{{params}}}\n\n"
        f"type Row is Data:\n  Row{{{fields}}}\n\n"
        f"def sql() -> String:\n  {bend_string(sql)}\n"
    )


class View(HTMLParser):
    """A strict fragment grammar with escaped text holes and static attributes."""

    def __init__(self, arguments):
        super().__init__(convert_charrefs=False)
        self.arguments = arguments
        self.stack = []
        self.parts = []

    def handle_starttag(self, tag, attrs):
        names = [key for key, _ in attrs]
        if tag not in TAGS or len(names) != len(set(names)) or any(
            key not in {"id", "class"} or value is None or "{" in value or "}" in value
            for key, value in attrs
        ):
            raise ValueError(f"unsupported element or attribute at line {self.getpos()[0]}")
        self.stack.append(tag)
        self.parts.append(bend_string(self.get_starttag_text()))

    def handle_endtag(self, tag):
        if not self.stack or self.stack.pop() != tag:
            raise ValueError(f"unexpected closing tag </{tag}> at line {self.getpos()[0]}")
        self.parts.append(bend_string(f"</{tag}>"))

    def handle_data(self, data):
        position = 0
        for hole in HOLE.finditer(data):
            self.literal(data[position:hole.start()])
            field = hole[1]
            if field not in self.arguments:
                raise ValueError(f"unknown view argument {field!r}")
            self.parts.append(f"escape({field})")
            position = hole.end()
        self.literal(data[position:])

    def literal(self, value):
        if any(char in value for char in "{}<>"):
            raise ValueError(f"unexpected markup or interpolation at line {self.getpos()[0]}")
        if value:
            self.parts.append(bend_string(value))

    def handle_entityref(self, name):
        self.parts.append(bend_string(f"&{name};"))

    def handle_charref(self, name):
        self.parts.append(bend_string(f"&#{name};"))

    def unsupported(self, *_):
        raise ValueError(f"unsupported markup at line {self.getpos()[0]}")

    handle_startendtag = handle_decl = handle_comment = handle_pi = unknown_decl = unsupported


ESCAPE = """def escape(s: String) -> String:
  match s:
    case SNil{}:
      ""
    case SCon{Chr{c}, rest}:
      match c:
        case 38:
          "&amp;" ++ escape(rest)
        case 60:
          "&lt;" ++ escape(rest)
        case 62:
          "&gt;" ++ escape(rest)
        case _:
          SCon{Chr{c}, escape(rest)}
"""


def view_module(source, arguments):
    view = View(arguments)
    view.feed(source)
    view.close()
    if view.stack:
        raise ValueError(f"unclosed tag <{view.stack[-1]}>")
    params = ", ".join(f"{name}: String" for name in arguments)
    body = " ++ ".join(view.parts) or '""'
    return (
        "import Base\n\ntype Html is Data:\n  Html{markup: String}\n\n"
        + ESCAPE
        + f"\ndef render({params}) -> Html:\n  Html{{{body}}}\n"
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("example", type=Path)
    args = parser.parse_args()
    example = args.example
    try:
        sql = (example / "notes.sql").read_text().strip()
        with psycopg.connect(os.environ["DATABASE_URL"]) as connection:
            query = query_module(connection, sql)
        view = view_module((example / "note.bwf.html").read_text(), ("heading", "body"))
        generated = example / "generated"
        generated.mkdir(exist_ok=True)
        (generated / "query.bend").write_text(query)
        (generated / "view.bend").write_text(view)
    except (KeyError, OSError, ValueError, psycopg.Error) as error:
        sys.exit(f"bwf: {error}")


if __name__ == "__main__":
    main()
