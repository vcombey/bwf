"""Lower BSX views and embed imported stylesheets before Bend compilation."""
from contextlib import contextmanager, nullcontext
from html import unescape
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

import typed_sql


IMPORT = re.compile(r'^import[ \t]+([^\s]+\.(?:bend|bsx|css))(?=[ \t]*$|[ \t]+)', re.MULTILINE)
IMPORT_ALIAS = re.compile(r'[ \t]+as[ \t]+([A-Za-z_][A-Za-z0-9_]*)')
TAILWIND_IMPORT = re.compile(r'''^[ \t]*@import\s+["']tailwindcss(?:/[^"']+)?["']''', re.MULTILINE)
GENERATED_SUFFIXES = {'.bsx', '.css'}
NAME = re.compile(r'[A-Za-z_:][A-Za-z_0-9:.-]*')
IDENTIFIER = r'[A-Za-z_][A-Za-z0-9_.]*'
DEFINITION = re.compile(rf'^(?:@unsafe[ \t]+)?def[ \t]+({IDENTIFIER})[ \t]*\(', re.MULTILINE)
RETURN = re.compile(rf'\s*->\s*({IDENTIFIER})\s*:')
PARAMETER = re.compile(rf'\s*[+~\-]?({IDENTIFIER})\s*:\s*(.+?)\s*', re.DOTALL)
DATA_TYPE = re.compile(rf'^type[ \t]+({IDENTIFIER})[ \t]+is[ \t]+Data[ \t]*:', re.MULTILINE)
CONSTRUCTOR = re.compile(rf'\s*({IDENTIFIER})\s*\{{')
TOP_LEVEL = re.compile(r'^[^ \t\n]', re.MULTILINE)
BINDING = re.compile(rf'[ \t]*\+?({IDENTIFIER})[ \t]*=[ \t]*(?!=)(.+)')
PAREN_TOKENS = re.compile(r'''#\{(?:[^#]|\#(?!\}))*#\}|#[^\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[()]''', re.DOTALL)
TOKEN = re.compile(r'[A-Za-z_][A-Za-z_0-9]*|=>|<>|.')
EXPRESSION_START = {':', '=', '=>', '(', '[', '{', ',', '<>', 'return'}
VOID = set('area base br col embed hr img input link meta param source track wbr'.split())


def literal(value):
    return json.dumps(value, ensure_ascii=False)


def compile_stylesheet(path, source):
    if not TAILWIND_IMPORT.search(source):
        return source
    for directory in path.parents:
        cli = directory / 'node_modules' / '.bin' / 'tailwindcss'
        if cli.is_file():
            return subprocess.check_output([cli, '--input', path, '--minify'], cwd=directory, text=True)
    raise RuntimeError(f'{path}: Tailwind CLI not installed. Run npm ci in the project root.')


def closing_parenthesis(source, start):
    depth = 0
    for token in PAREN_TOKENS.finditer(source, start):
        depth += (token[0] == '(') - (token[0] == ')')
        if token[0] == ')' and depth == 0:
            return token.end()
    return None


def simple_parameters(source):
    stack = []
    start = 0
    for index, char in enumerate(source + ','):
        if char in '(<[{':
            stack.append({'(': ')', '<': '>', '[': ']', '{': '}'}[char])
        elif stack and char == stack[-1] and source[index - 1:index + 1] != '->':
            stack.pop()
        elif char == ',' and not stack:
            match = PARAMETER.fullmatch(source[start:index])
            if match:
                yield match.groups()
            start = index + 1


def signatures(source):
    for definition in DEFINITION.finditer(source):
        end = closing_parenthesis(source, definition.end() - 1)
        if end is None:
            continue
        result = RETURN.match(source, end)
        parameters = dict(simple_parameters(source[definition.end():end - 1]))
        yield definition.start(), end, definition[1], result[1] if result else None, parameters


def imported_modules(path, source):
    result = {}
    for dependency in IMPORT.finditer(source):
        alias = IMPORT_ALIAS.match(source, dependency.end())
        if alias:
            result[alias[1]] = (path.parent / dependency[1]).resolve()
    return result


def sql_record(name, source, imported_sources):
    alias, _, member = name.partition('.')
    if alias in imported_sources and member:
        source, prefix = imported_sources[alias], alias + '.'
    else:
        member, prefix = name, ''

    def mask(token):
        return re.sub(r'[^\n]', ' ', token[0]) if token[0][0] in "#\"'" else token[0]

    def fail(_offset=0, _message=''):
        raise ValueError(f'SQL record {name} must be a non-generic Bend Data type with one named-field constructor')

    source = PAREN_TOKENS.sub(mask, source)
    declaration = next((item for item in DATA_TYPE.finditer(source) if item[1] == member), None)
    if declaration is None:
        fail()
    next_declaration = TOP_LEVEL.search(source, declaration.end())
    body = source[declaration.end():next_declaration.start() if next_declaration else len(source)]
    constructor = CONSTRUCTOR.match(body)
    if constructor is None:
        fail()
    end = typed_sql.bend_end(body, constructor.end(), '{', '}', fail)
    fields = [field for field, _ in simple_parameters(body[constructor.end():end])]
    if not fields or body[end + 1:].strip():
        fail()
    return prefix + constructor[1], fields


def is_html_type(name, module, imports, html_module):
    if name is None or html_module is None:
        return False
    alias, separator, member = name.rpartition('.')
    if separator:
        return member == 'Html' and imports[module].get(alias) == html_module
    return name == 'Html' and module == html_module


def html_signatures(path, imports, declarations):
    aliases = imports[path]
    html_module = aliases.get('Html')
    local = declarations[path]
    functions = {
        prefix + name
        for prefix, module in [('', path), *((alias + '.', target) for alias, target in aliases.items())]
        for _, _, name, returns, _ in declarations.get(module, [])
        if is_html_type(returns, module, imports, html_module)
    }
    scopes = []
    for begin, end, _, _, parameters in local:
        html_parameters = {name: is_html_type(kind, path, imports, html_module)
                           for name, kind in parameters.items()}
        scopes.append((begin, end, html_parameters))
    return functions, scopes


def html_expression(value, functions, html_variables):
    value = value.strip()
    while value.startswith('(') and closing_parenthesis(value, 0) == len(value):
        value = value[1:-1].strip()
    if html_variables.get(value, False):
        return True
    call = re.match(rf'({IDENTIFIER})[ \t]*\(', value)
    if call:
        return (call[1] not in html_variables and call[1] in functions
                and closing_parenthesis(value, call.end() - 1) == len(value))
    return (value.startswith(('<>', 'Html.Element{', 'Html.Void{', 'Html.Fragment{'))
            or (value.startswith('<') and NAME.match(value, 1) is not None))


class Source:
    def __init__(self, path, text, html_functions=(), scopes=()):
        self.path = path
        self.text = text
        self.pos = 0
        self.html_functions = html_functions
        self.scopes = scopes

    def html_variables(self, position):
        for begin, end, parameters in reversed(self.scopes):
            if begin <= position:
                html = parameters.copy()
                # Follow simple leading let bindings in the function body.
                for line in self.text[end:position].splitlines()[1:]:
                    if not line.strip() or line.lstrip().startswith('#'):
                        continue
                    binding = BINDING.fullmatch(line)
                    if not binding:
                        break
                    name, value = binding.groups()
                    html[name] = html_expression(value, self.html_functions, html)
                return html
        return {}

    def error(self, message):
        line = self.text.count('\n', 0, self.pos) + 1
        column = self.pos - self.text.rfind('\n', 0, self.pos)
        raise ValueError(f'{self.path}:{line}:{column}: {message}')

    def take(self, value):
        if self.text.startswith(value, self.pos):
            self.pos += len(value)
            return True
        return False

    def expect(self, value):
        if not self.take(value):
            self.error(f'Expected {value!r}')

    def space(self):
        while self.pos < len(self.text) and self.text[self.pos].isspace():
            self.pos += 1

    def name(self):
        match = NAME.match(self.text, self.pos)
        if not match:
            self.error('Expected an HTML name')
        self.pos = match.end()
        return match[0]

    def quoted(self, *, bend=False):
        start = self.pos
        quote = self.text[self.pos]
        self.pos += 1
        while self.pos < len(self.text):
            if self.take(quote):
                return self.text[start:self.pos]
            if bend and self.take('\\'):
                self.pos += 1
            else:
                self.pos += 1
        self.error('Unterminated string')

    def code(self, *, in_hole=False):
        output = []
        # After an operand, "<" belongs to Bend's comparison or type arguments.
        can_start = True
        braces = 0
        while self.pos < len(self.text):
            char = self.text[self.pos]
            if char.isspace():
                output.append(char)
                self.pos += 1
                if char == '\n':
                    can_start = True
            elif char == '#':
                end = self.text.find('\n', self.pos)
                if end < 0:
                    end = len(self.text)
                output.append(self.text[self.pos:end])
                self.pos = end
            elif char in ('"', "'"):
                output.append(self.quoted(bend=True))
                can_start = False
            elif can_start and char == '<' and (
                self.text.startswith('<>', self.pos) or NAME.match(self.text, self.pos + 1)
            ):
                start = self.pos
                element = self.element()
                missing_lines = self.text.count('\n', start, self.pos) - element.count('\n')
                output.append('(' + element + '\n' * missing_lines + ')')
                can_start = False
            else:
                if in_hole and char == '}' and braces == 0:
                    self.pos += 1
                    return ''.join(output)
                match = TOKEN.match(self.text, self.pos)
                token = match[0]
                self.pos = match.end()
                braces += (token == '{') - (token == '}')
                can_start = token in EXPRESSION_START
                output.append(token)
        if in_hole:
            self.error('Unterminated BSX expression')
        return ''.join(output)

    def expression(self):
        value = self.code(in_hole=True)
        if not value.strip():
            self.error('Expected a Bend expression between braces')
        return f'({value})'

    def attributes(self):
        fields = []
        while True:
            self.space()
            if self.take('/>'):
                return True, '[' + ', '.join(fields) + ']'
            if self.take('>'):
                return False, '[' + ', '.join(fields) + ']'
            name = self.name()
            self.space()
            value = literal(name)
            if self.take('='):
                self.space()
                if self.take('{'):
                    value = self.expression()
                elif self.text[self.pos:self.pos + 1] in ('"', "'"):
                    value = literal(unescape(self.quoted()[1:-1]))
                else:
                    self.error('Expected a quoted attribute or a Bend expression')
            fields.append(f'Text.Field{{{literal(name)}, {value}}}')

    def children(self, tag):
        nodes = []
        while self.pos < len(self.text):
            if self.take('</'):
                closing = self.name() if tag else ''
                if closing != tag:
                    self.error(f'Expected </{tag}>, found </{closing}>')
                self.space()
                self.expect('>')
                return '[' + ', '.join(nodes) + ']'
            if self.text[self.pos] == '<':
                nodes.append(self.element())
            elif self.take('{'):
                explicit_html = self.take('@')
                position = self.pos
                value = self.expression()
                html_node = explicit_html or html_expression(value, self.html_functions, self.html_variables(position))
                nodes.append(value if html_node else f'Html.Text{{{value}}}')
            else:
                start = self.pos
                while self.pos < len(self.text) and self.text[self.pos] not in '<{':
                    self.pos += 1
                value = self.text[start:self.pos]
                if value.strip() or '\n' not in value:
                    nodes.append(f'Html.Text{{{literal(unescape(value))}}}')
        self.error(f'Expected </{tag}>')

    def element(self):
        self.expect('<')
        if self.take('>'):
            return 'Html.Fragment{' + self.children('') + '}'
        tag = self.name()
        if tag.lower() in ('script', 'style'):
            self.error(f'Use a static asset or an existing Bend HTML helper for <{tag}>')
        self_closing, attributes = self.attributes()
        if tag.lower() in VOID:
            return f'Html.Void{{{literal(tag)}, {attributes}}}'
        children = '[]' if self_closing else self.children(tag)
        return f'Html.Element{{{literal(tag)}, {attributes}, {children}}}'


def modules(entry):
    sources = {}
    sql_blocks = {}
    syntax = {}
    pending = [entry]
    while pending:
        path = pending.pop()
        if path in sources:
            continue
        text = path.read_text()
        sources[path] = text
        sql_blocks[path] = list(typed_sql.queries(path, text)) if path.suffix == '.bend' else []
        parts, start = [], 0
        for block in sql_blocks[path]:
            parts.append(text[start:block.start])
            parts.append(''.join('\n' if char == '\n' else ' ' for char in text[block.start:block.end]))
            start = block.end
        parts.append(text[start:])
        syntax[path] = ''.join(parts)
        for match in IMPORT.finditer(syntax[path]):
            imported = (path.parent / match[1]).resolve()
            if imported.is_file():
                pending.append(imported)
    return sources, syntax, sql_blocks


@contextmanager
def bend_source(entry, database, sql_locations):
    entry = entry.resolve()
    sources, syntax, sql_blocks = modules(entry)
    has_sql = any(sql_blocks.values())
    project = Path(__file__).resolve().parents[1]
    sql_lib = project / 'libs/sql/Sql.bend'
    if has_sql:
        libs, _, _ = modules(sql_lib)
        sources.update({path: text for path, text in libs.items() if path not in sources})
        text_lib = project / 'libs/http/Text.bend'
        sources.setdefault(text_lib, text_lib.read_text())
    if not has_sql and not any(path.suffix in GENERATED_SUFFIXES for path in sources):
        yield entry
        return

    root = Path(os.path.commonpath([path.parent for path in sources]))
    imports = {path: imported_modules(path, text) for path, text in syntax.items()}
    declarations = {path: list(signatures(text)) for path, text in syntax.items() if path.suffix != '.css'}
    with TemporaryDirectory(prefix='bwf-bend-') as directory, (database() if has_sql else nullcontext()) as db:
        stage = Path(directory)
        for path, text in sources.items():
            target = stage / path.relative_to(root).with_suffix('.bend')
            if target.exists():
                raise ValueError(f'Multiple sources produce {path.with_suffix(".bend")}')
            target.parent.mkdir(parents=True, exist_ok=True)
            if path.suffix == '.bsx':
                text = Source(path, text, *html_signatures(path, imports, declarations)).code()
            elif path.suffix == '.css':
                css = compile_stylesheet(path, text)
                text = f'import Base\n\ndef content() -> String:\n  {literal(css)}\n'
            elif sql_blocks.get(path):
                imported_sources = {alias: syntax[module] for alias, module in imports[path].items() if module in syntax}
                text, positions = typed_sql.lower(
                    path, target, text, syntax[path], sql_blocks[path], declarations[path], imports[path],
                    project / 'src/Bwf/Controller.bend', db, stage / sql_lib.relative_to(root), sql_lib,
                    lambda name: sql_record(name, syntax[path], imported_sources),
                )
                sql_locations.update(positions)
            text = IMPORT.sub(
                lambda match: match[0][:-4] + '.bend' if Path(match[1]).suffix in GENERATED_SUFFIXES else match[0],
                text,
            )
            target.write_text(text)
            effects = path.parent / 'effs'
            if effects.is_dir() and not (target.parent / 'effs').exists():
                shutil.copytree(effects, target.parent / 'effs')
        yield stage / entry.relative_to(root).with_suffix('.bend')
