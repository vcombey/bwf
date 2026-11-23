"""Compile a restricted HTML fragment into a Bend function."""

from html import escape
from html.parser import HTMLParser
import re


HOLE = re.compile(r"\{([a-z][a-z0-9_]*)\}")
TAGS = {"article", "div", "h1", "h2", "p", "section", "span", "ul", "li"}


def bend_string(value):
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    escaped = escaped.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
    return f'"{escaped}"'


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
        attributes = "".join(f' {key}="{escape(value, quote=True)}"' for key, value in attrs)
        self.parts.append(bend_string(f"<{tag}{attributes}>"))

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
            self.parts.append(f"Html.escape(arg_{field})")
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


def module(source, arguments):
    view = View(arguments)
    view.feed(source)
    view.close()
    if view.stack:
        raise ValueError(f"unclosed tag <{view.stack[-1]}>")
    params = ", ".join(f"arg_{name}: String" for name in arguments)
    body = " ++ ".join(view.parts) or '""'
    return (
        "import Base\nimport ./bwf_html.bend as Html\n\n"
        f"def render({params}) -> Html.Html:\n  Html.Html{{{body}}}\n"
    )
