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
import openapi_routes


IMPORT = re.compile(r'^import[ \t]+([^\s]+\.(?:bend|bsx|css|yaml|yml|json))(?=[ \t]*$|[ \t]+)', re.MULTILINE)
IMPORT_ALIAS = re.compile(r'[ \t]+as[ \t]+([A-Za-z_][A-Za-z0-9_]*)')
TAILWIND_IMPORT = re.compile(r'''^[ \t]*@import\s+["']tailwindcss(?:/[^"']+)?["']''', re.MULTILINE)
CONTRACT_SUFFIXES = {'.yaml', '.yml', '.json'}
GENERATED_SUFFIXES = {'.bsx', '.css'} | CONTRACT_SUFFIXES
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
    def __init__(self, path, text, html_functions=(), scopes=(), contracts=None, check_component=None):
        self.contracts = contracts or {}
        self.form_operation = None
        self.check_component = check_component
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
                return True, fields
            if self.take('>'):
                return False, fields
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
            fields.append((name, value))

    def route_attributes(self, tag, fields):
        values = {key.lower(): value for key, value in fields}
        operation = self.form_operation
        if operation and tag == 'form':
            self.error('A typed form cannot contain another form')
        if operation and any(key in values for key in ('formmethod', 'formaction', 'formenctype')):
            self.error('A typed form cannot override its destination on a submit button')
        allowed = ({p.name for p in operation.query} if operation and operation.method == 'GET'
                   else operation.body_fields if operation else None)
        if allowed is not None and tag in ('input', 'select', 'textarea', 'button') and 'name' in values:
            name = values['name']
            if not name.startswith('"') or json.loads(name) not in allowed:
                self.error(f'Unknown form field {name} for {operation.name}')
        fallback = {'form': 'action', 'a': 'href'}.get(tag)
        form_op = None
        lowered = []
        for key, value in fields:
            attr = key.lower()
            hx = attr.removeprefix('data-')
            is_destination = attr == fallback or hx in ('hx-get', 'hx-post', 'hx-put', 'hx-patch', 'hx-delete')
            if self.contracts and is_destination and re.match(r'^\(\s*url\s*\(', value):
                if len(values) != len(fields):
                    self.error('Duplicate attribute on a typed link or form')
                if attr == fallback:
                    method = values.get('method', '"get"') if tag == 'form' else '"get"'
                    if not method.startswith('"') or json.loads(method).lower() not in ('get', 'post'):
                        self.error('Use a literal GET or POST method on a typed form')
                    verb = json.loads(method).upper()
                else:
                    verb = hx[3:].upper()
                value, op = self.typed_url(tag, verb, value, values)
                if tag == 'form':
                    if form_op and form_op is not op:
                        self.error('Typed form destinations must use the same operation')
                    form_op = op
            lowered.append((key, value))
        return lowered, form_op

    def typed_url(self, tag, verb, value, values):
        match = re.fullmatch(r'\(\s*url\s*\(\s*("(?:[^"\\]|\\.)*")\s*\)\s*\)', value)
        if not match:
            self.error('url() needs one literal OpenAPI path template')
        template = json.loads(match[1])
        if tag == 'form' and verb == 'GET' and '?' in template:
            self.error('GET form query values belong in named form controls')
        path = template.partition('?')[0]
        routes = [(alias, c.operations[verb, path]) for alias, c in self.contracts.items() if (verb, path) in c.operations]
        if len(routes) != 1:
            problem = 'Unknown' if not routes else 'Ambiguous'
            self.error(f'{problem} OpenAPI route {verb} {path}')
        alias, op = routes[0]
        if tag == 'form' and verb == 'POST':
            if op.has_request_body and op.form is None:
                self.error(f'{op.name} does not accept URL-encoded forms')
            encoding = values.get('enctype', '"application/x-www-form-urlencoded"')
            if not encoding.startswith('"') or json.loads(encoding).lower() != 'application/x-www-form-urlencoded':
                self.error('A typed POST form requires application/x-www-form-urlencoded')
        try:
            call = op.call(alias, template, browser_query=tag == 'form' and verb == 'GET')
        except ValueError as e:
            self.error(str(e))
        return call, op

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
                if self.form_operation and self.check_component and html_node:
                    match = re.match(rf'\(\s*({IDENTIFIER})\s*\(', value)
                    if match and match[1] in self.html_functions:
                        self.check_component(self.path, match[1], self.form_operation)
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
        self_closing, fields = self.attributes()
        fields, operation = self.route_attributes(tag.lower(), fields)
        attributes = '[' + ', '.join(f'Text.Field{{{literal(name)}, {value}}}' for name, value in fields) + ']'
        if tag.lower() in VOID:
            return f'Html.Void{{{literal(tag)}, {attributes}}}'
        outer = self.form_operation
        if tag.lower() == 'form':
            self.form_operation = operation
        children = '[]' if self_closing else self.children(tag)
        self.form_operation = outer
        return f'Html.Element{{{literal(tag)}, {attributes}, {children}}}'


def output_name(source):
    stem = source.stem.replace('.', '_') if source.suffix in CONTRACT_SUFFIXES else source.stem
    return stem + '.bend'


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
        if path.suffix in CONTRACT_SUFFIXES:
            syntax[path] = ''
            sql_blocks[path] = []
            continue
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
            elif imported.suffix in CONTRACT_SUFFIXES:
                raise ValueError(f'{path}: OpenAPI import not found: {match[1]}')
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

    contracts = {path: openapi_routes.Contract(path, sources[path]) for path in sources if path.suffix in CONTRACT_SUFFIXES}
    url_lib = project / 'libs/openapi/Url.bend'
    text_lib = project / 'libs/http/Text.bend'
    route_lib = project / 'src/Bwf/Route.bend'
    api_libs = {'Text': text_lib, 'Url': url_lib, 'Route': route_lib,
                'Contract': project/'src/Bwf/Contract.bend', 'Controller': project/'src/Bwf/Controller.bend',
                'Router': project/'src/Bwf/Router.bend', 'Http': project/'libs/http/Http.bend',
                'Html': project/'libs/html/Html.bend', 'Json': project/'libs/json/Json.bend'}
    generated = {}
    if contracts:
        for path, contract in contracts.items():
            paths = {alias: os.path.relpath(lib, path.parent) for alias, lib in api_libs.items()}
            generated[path] = contract.source({alias: name if name.startswith('.') else './'+name for alias,name in paths.items()})
        for lib in api_libs.values():
            for module, source in modules(lib)[0].items():
                sources.setdefault(module, source)
    root = Path(os.path.commonpath([path.parent for path in sources]))
    imports = {path: imported_modules(path, text) for path, text in syntax.items()}
    declarations = {path: list(signatures(text)) for path, text in syntax.items() if path.suffix != '.css'}
    checked_components = set()

    def source_parser(path, text):
        visible = {alias: contracts[target] for alias, target in imports[path].items() if target in contracts}
        return Source(path, text, *html_signatures(path, imports, declarations), contracts=visible, check_component=check_component)

    def check_component(caller, name, operation):
        alias, dot, member = name.partition('.')
        path = imports[caller].get(alias) if dot else caller
        if not path or path.suffix != '.bsx':
            return
        name = member if dot else name
        key = (path, name, id(operation))
        if key in checked_components:
            return
        checked_components.add(key)
        for start, signature_end, declared, _, _ in declarations[path]:
            if declared == name:
                # Keep original source coordinates for diagnostics inside a shared BSX fragment.
                end = TOP_LEVEL.search(syntax[path], signature_end)
                parser = source_parser(path, sources[path][:end.start() if end else None])
                parser.pos = start
                parser.form_operation = operation
                parser.code()
                break

    with TemporaryDirectory(prefix='bwf-bend-') as directory, (database() if has_sql else nullcontext()) as db:
        stage = Path(directory)
        for path, text in sources.items():
            target = stage / path.relative_to(root).with_name(output_name(path))
            if target.exists():
                raise ValueError(f'Multiple sources produce {path.with_suffix(".bend")}')
            target.parent.mkdir(parents=True, exist_ok=True)
            if path.suffix == '.bsx':
                text = source_parser(path, text).code()
            elif path in contracts:
                text = generated[path]
            elif path.suffix == '.css':
                css = compile_stylesheet(path, text)
                text = f'import Base\n\ndef content() -> String:\n  {literal(css)}\n'
            elif sql_blocks.get(path):
                imported_sources = {alias: generated.get(module, syntax[module]) for alias, module in imports[path].items() if module in syntax}
                text, positions = typed_sql.lower(
                    path, target, text, syntax[path], sql_blocks[path], declarations[path], imports[path],
                    project / 'src/Bwf/Controller.bend', db, stage / sql_lib.relative_to(root), sql_lib,
                    lambda name: sql_record(name, syntax[path], imported_sources),
                )
                sql_locations.update(positions)
            text = IMPORT.sub(
                lambda match: match[0][:-len(Path(match[1]).name)] + output_name(Path(match[1]))
                if Path(match[1]).suffix in GENERATED_SUFFIXES else match[0],
                text,
            )
            target.write_text(text)
            effects = path.parent / 'effs'
            if effects.is_dir() and not (target.parent / 'effs').exists():
                shutil.copytree(effects, target.parent / 'effs')
        yield stage / entry.relative_to(root).with_name(output_name(entry))
