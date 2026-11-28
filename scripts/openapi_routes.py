"""Compile local OpenAPI 3.0 and 3.1 path/query contracts into typed Bend URL builders."""

from collections import Counter
from dataclasses import dataclass
import json
import re
from openapi_server import Server
from openapi_schema import ANNOTATIONS, identifier, type_name
from urllib.parse import unquote


ID = r'[A-Za-z_][A-Za-z_0-9]*'
CAPTURE = re.compile(r'\{(' + ID + r')\}')
METHODS = {'get', 'post', 'put', 'patch', 'delete', 'head', 'options', 'trace'}
METADATA = ANNOTATIONS
BUILTINS = {
    'string': ('String', 'Url.string', 'Url.parse_string'),
    'boolean': ('Bool', 'Url.boolean', 'Url.parse_bool'),
    'number': ('String', 'Url.string', 'Url.parse_string'),
    'integer': ('U32', 'U32.show', 'Url.parse_u32'),
}


def enum_definition(name, tags, values):
    return [
        f'type {name} is Data:',
        *(f'  {tag}{{}}' for tag in tags),
        f'\ndef encode_{name}(value: {name}) -> String:',
        '  match value:',
        *(f'    case {tag}{{}}: {literal(v)}' for tag, v in zip(tags, values)),
        f'\ndef decode_{name}(s: String) -> Result<&2, &2, String, {name}>:',
        '  match s:',
        *(f'    case {literal(v)}: Done{{{tag}{{}}}}' for tag, v in zip(tags, values)),
        f'    case _: Fail{{"Invalid {name}"}}',
    ]


def literal(s):
    return json.dumps(s, ensure_ascii=False)


def symbol(s):
    if not isinstance(s, str) or not re.fullmatch(ID, s):
        raise ValueError(f'Expected a Bend identifier, got {s!r}')
    return s


def load_document(path, text):
    if path.suffix == '.json':

        def unique_keys(pairs):
            obj = dict(pairs)
            if len(obj) != len(pairs):
                raise ValueError('Duplicate OpenAPI JSON key')
            return obj

        return json.loads(text, object_pairs_hook=unique_keys)
    try:
        import yaml
    except ImportError as error:
        raise ValueError('OpenAPI imports require PyYAML (pip install -r requirements.txt)') from error

    class Loader(yaml.SafeLoader):
        def construct_mapping(self, node, deep=False):
            result = super().construct_mapping(node, deep)
            if len(result) != len(node.value):
                raise ValueError(f'Duplicate YAML key at line {node.start_mark.line + 1}')
            return result

    # OpenAPI YAML uses JSON-style booleans. In particular, on/off are wire strings.
    Loader.yaml_implicit_resolvers = {
        char: [
            (tag, regex)
            for tag, regex in entries
            if tag
            not in (
                'tag:yaml.org,2002:bool',
                'tag:yaml.org,2002:timestamp',
                'tag:yaml.org,2002:int',
                'tag:yaml.org,2002:float',
            )
        ]
        for char, entries in yaml.SafeLoader.yaml_implicit_resolvers.items()
    }
    Loader.add_implicit_resolver('tag:yaml.org,2002:bool', re.compile(r'^(?:true|false)$', re.I), list('tTfF'))
    int_tag = 'tag:yaml.org,2002:int'
    float_tag = 'tag:yaml.org,2002:float'
    Loader.add_implicit_resolver(
        int_tag, re.compile(r'^(?:[-+]?[0-9]+|0o[0-7]+|0x[0-9a-fA-F]+)$'), list('-+0123456789')
    )
    Loader.add_constructor(
        int_tag, lambda loader, node: int(node.value, 0 if node.value.startswith(('0o', '0x')) else 10)
    )
    Loader.add_implicit_resolver(
        float_tag,
        re.compile(r'^[-+]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][-+]?[0-9]+)?$'),
        list('-+.0123456789'),
    )
    try:
        return yaml.load(text, Loader=Loader)
    except yaml.YAMLError as error:
        raise ValueError(str(error)) from error


def excluded_strings(schema):
    if 'not' not in schema:
        return []
    rule = schema['not']
    if isinstance(rule, dict):
        if set(rule) == {'const'} and isinstance(rule['const'], str):
            return [rule['const']]
        if (
            set(rule) == {'enum'}
            and isinstance(rule['enum'], list)
            and all(isinstance(s, str) for s in rule['enum'])
        ):
            return rule['enum']
    raise ValueError('Only a string const or string enum exclusion is supported')


def integer_bounds(schema):
    ranges = {
        None: (None, None),
        'unix-time': (None, None),
        'uint32': (0, 2**32 - 1),
        'int32': (-(2**31), 2**31 - 1),
        'int64': (-(2**63), 2**63 - 1),
    }
    if schema.get('format') not in ranges:
        raise ValueError(f'Unsupported integer format {schema.get("format")}')
    lower, upper = ranges[schema.get('format')]
    for key in ('minimum', 'maximum'):
        if key in schema and type(schema[key]) is not int:
            raise ValueError(f'Expected integer {key}')
    lo = max((v for v in (lower, schema.get('minimum')) if v is not None), default=None)
    hi = min((v for v in (upper, schema.get('maximum')) if v is not None), default=None)
    if lo is not None and hi is not None and hi < lo:
        raise ValueError('Empty integer interval')
    return lo, hi


def accepts(schema, text):
    """Can this parameter accept the concrete segment of a competing route?"""
    kind = schema['type']
    if kind == 'integer':
        if not re.fullmatch(r'-?[0-9]+', text):
            return False
        lo, hi = integer_bounds(schema)
        value = int(text)
        return (lo is None or value >= lo) and (hi is None or value <= hi)
    if kind == 'number':
        return bool(re.fullmatch(r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?', text))
    if kind == 'boolean':
        return text in ('true', 'false')
    return (
        ('enum' not in schema or text in schema['enum'])
        and schema.get('minLength', 0) <= len(text) <= schema.get('maxLength', len(text))
        and ('pattern' not in schema or bool(re.fullmatch(schema['pattern'], text)))
        and text not in excluded_strings(schema)
    )


def overlap(left, left_schemas, right, right_schemas):
    a, b = left.split('/'), right.split('/')
    if len(a) != len(b):
        return False
    for x, y in zip(a, b):
        xc, yc = CAPTURE.fullmatch(x), CAPTURE.fullmatch(y)
        if xc and yc:
            continue
        if xc:
            if not accepts(left_schemas[xc[1]], y):
                return False
        elif yc:
            if not accepts(right_schemas[yc[1]], x):
                return False
        elif x != y:
            return False
    return True


@dataclass(frozen=True)
class Parameter:
    name: str
    codec: tuple
    required: bool

    @property
    def type(self):
        return self.codec[0] if self.required else f'Maybe<&2, {self.codec[0]}>'


@dataclass
class Operation:
    name: str
    path: str
    captures: list
    query: list
    body_fields: set | None
    form: list | None
    method: str
    has_request_body: bool
    body_name: str | None = None

    def source(self):
        args = self.captures + self.query
        names = {p.name: f'a{i}' for i, p in enumerate(self.captures)}
        parts = []
        for segment in self.path.split('/')[1:]:
            match = CAPTURE.fullmatch(segment)
            if match:
                p = next(p for p in self.captures if p.name == match[1])
                parts += ['"/"', f'Text.encode({p.codec[1]}({names[p.name]}))']
            else:
                parts.append(literal('/' + segment))
        params = ', '.join(f'a{i}: {p.type}' for i, p in enumerate(args))
        capture_count = len(self.captures)
        path_params = ', '.join(f'a{i}: {p.type}' for i, p in enumerate(self.captures))
        path_args = ', '.join(f'a{i}' for i in range(capture_count))
        lines = [
            f'def path_{self.name}({path_params}) -> String:',
            '  ' + ' ++ '.join(parts),
            f'\ndef url_{self.name}({params}) -> String:',
        ]
        query = '""'
        for i, p in enumerate(self.query, len(self.captures)):
            name = literal(p.name)
            call = (
                f'Url.append({query}, {name}, {p.codec[1]}(a{i}))'
                if p.required
                else f'Url.optional({p.codec[0]}, {p.codec[1]}, {query}, {name}, a{i})'
            )
            query = f'q{i}'
            lines.append(f'  {query} = {call}')
        lines.append(f'  path_{self.name}({path_args})' + (f' ++ {query}' if self.query else ''))
        return '\n'.join(lines)

    def record(self, suffix, params, *, closed=False, name=None):
        name = name or self.name[:1].upper() + self.name[1:] + suffix
        result = f'Result<&2, &2, String, {name}>'
        fields = ', '.join(f'{identifier(p.name)}: {p.type}' for p in params)
        lines = [
            f'type {name} is Data:',
            f'  {name}{{{fields}}}',
            f'\ndef decode_{name}(input: List<&2, Text.Field>) -> {result}:',
            '  +fields = input',
            f'  do {result}:',
        ]
        if closed:
            allowed = ', '.join(literal(k) for k in ['_csrf', *(p.name for p in params)])
            lines.append(f'    checked : Unit <- Url.known(fields, [{allowed}])')
        for i, p in enumerate(params):
            kind, _, decoder = p.codec
            key = literal(p.name)
            lines.append(f'    v{i} : Maybe<&2, String> <- Url.unique(fields, {key})')
            call = (
                f'Url.required({kind}, {decoder}, {key}, v{i})'
                if p.required
                else f'Url.read_optional({kind}, {decoder}, v{i})'
            )
            lines.append(f'    a{i} : {p.type} <- {call}')
        lines.append(f'    return {name}{{' + ', '.join(f'a{i}' for i in range(len(params))) + '}')
        return name, '\n'.join(lines)

    def server_source(self):
        chunks = []
        if self.captures:
            kind, record = self.record('Path', self.captures)
            chunks.append(record)
            args = [f'a{i}' for i in range(len(self.captures))]
            fields = ', '.join(
                f'Text.Field{{{literal(p.name)}, {p.codec[1]}({arg})}}' for p, arg in zip(self.captures, args)
            )
            chunks.append(
                f'def encode_{kind}(value: {kind}) -> List<&2, Text.Field>:\n'
                f'  {kind}{{{", ".join(args)}}} = value\n  [{fields}]'
            )
            pattern = CAPTURE.sub(lambda m: ':' + m[1], self.path)
            expr = f'Route.Route{{{literal(self.method)}, {literal(pattern)}, decode_{kind}, encode_{kind}}}'
        else:
            kind = 'Unit'
            expr = f'Route.static({literal(self.method)}, {literal(self.path)})'
        chunks.append(f'def route_{self.name}() -> Route.Route<{kind}>:\n  {expr}')
        for suffix, params in [('Query', self.query), ('Body', self.form)]:
            if (
                params is not None
                and (params or suffix == 'Body')
                and not (suffix == 'Body' and self.body_name)
            ):
                chunks.append(
                    self.record(suffix, params, closed=suffix == 'Body' and self.body_fields is not None)[1]
                )
        return '\n\n'.join(chunks)

    def call(self, alias, template, browser_query=False):
        args = [p.name for p in self.captures]
        if browser_query:
            return f'{alias}.path_{self.name}({", ".join(args)})'
        _, sep, query = template.partition('?')
        if sep and not query:
            raise ValueError('Empty query template')
        values = {}
        params = {p.name: p for p in self.query}
        for pair in query.split('&') if query else []:
            key, equals, hole = pair.partition('=')
            match = CAPTURE.fullmatch(hole if equals else key)
            if not match:
                raise ValueError(f'Expected {{name}} or key={{variable}}, got {pair!r}')
            key = key if equals else match[1]
            if key not in params:
                raise ValueError(f'Unknown query parameter {key!r} for {self.name}')
            if key in values:
                raise ValueError(f'Duplicate query parameter {key!r}')
            values[key] = match[1]
        for p in self.query:
            if p.required and p.name not in values:
                raise ValueError(f'Missing required query parameter {p.name!r}')
        args.extend(values.get(p.name, 'None{}') for p in self.query)
        return f'{alias}.url_{self.name}({", ".join(args)})'


class Contract:
    def __init__(self, path, text):
        try:
            self._initialize(load_document(path, text))
        except (KeyError, IndexError, TypeError, AttributeError, ValueError) as error:
            raise ValueError(f'{path}: {error}') from error

    @classmethod
    def from_document(cls, doc):
        instance = cls.__new__(cls)
        try:
            instance._initialize(doc)
        except (KeyError, IndexError, TypeError, AttributeError) as error:
            raise ValueError(f'Invalid OpenAPI document: {error}') from error
        return instance

    def _initialize(self, doc):
        self.doc = doc
        version = doc.get('openapi') if isinstance(doc, dict) else None
        if not isinstance(version, str) or not re.fullmatch(r'3\.[01]\.[0-9]+', version):
            raise ValueError('Expected OpenAPI 3.0.x or 3.1.x')
        self.legacy = version.startswith('3.0.')
        info = doc.get('info', {})
        if not all(isinstance(info.get(k), str) for k in ('version', 'title')):
            raise ValueError('Expected info.title and info.version strings')
        if doc.get('webhooks'):
            raise ValueError('Unsupported webhooks')
        self.operations, self.types, self.definitions, self.bodies = {}, {}, {}, {}
        self.enums = {}
        self.server = Server(self)
        self.read_paths()

    def schema(self, raw):
        name, obj = self.resolve(raw)
        if obj is True and not self.legacy:
            obj = {}
        if not isinstance(obj, dict):
            raise ValueError('Unsupported boolean or malformed schema')
        shape = {k: v for k, v in obj.items() if k not in ANNOTATIONS and not k.startswith('x-')}
        if self.legacy and 'nullable' in shape:
            nullable = shape.pop('nullable')
            if not isinstance(nullable, bool):
                raise ValueError('Expected boolean nullable')
            if nullable and isinstance(shape.get('type'), str):
                shape['type'] = [shape['type'], 'null']
            elif nullable:
                raise ValueError('Nullable OpenAPI 3.0 composition requires an explicit type')
        return name, shape

    def resolve(self, obj):
        name = None
        seen = set()
        while isinstance(obj, dict):
            if '$ref' not in obj:
                shape = {k: v for k, v in obj.items() if k not in ANNOTATIONS and not k.startswith('x-')}
                if (
                    len(shape) == 1
                    and (key := next(iter(shape))) in ('allOf', 'oneOf', 'anyOf')
                    and isinstance(shape[key], list)
                    and len(shape[key]) == 1
                ):
                    obj = shape[key][0]
                    continue
                break
            ref = obj['$ref']
            if set(obj) - {'$ref', 'description', 'summary'} or not ref.startswith('#/') or ref in seen:
                raise ValueError(f'Unsupported or circular reference {ref}')
            seen.add(ref)
            obj = self.doc
            for key in unquote(ref[2:]).split('/'):
                key = key.replace('~1', '/').replace('~0', '~')
                if isinstance(obj, list) and re.fullmatch(r'0|[1-9][0-9]*', key):
                    key = int(key)
                obj = obj[key]
            if name is None:
                name = unquote(ref).rsplit('/', 1)[1].replace('~1', '/').replace('~0', '~')
        return name, obj

    def codec(self, raw, suggested, *, segment=False):
        named, schema = self.schema(raw)
        name = type_name(named) if named else symbol(suggested)
        kind = schema.get('type')
        if not isinstance(kind, str) or kind not in BUILTINS:
            raise ValueError(f'{name}: unsupported URL type {kind!r}')
        allowed = {
            'number': {'format'},
            'string': {'format', 'enum', 'minLength', 'maxLength', 'pattern', 'not'},
            'integer': {'minimum', 'maximum', 'format'},
            'boolean': set(),
        }[kind]
        extra = schema.keys() - METADATA - allowed - {'type'}
        if extra:
            raise ValueError(f'{name}: unsupported URL schema keywords {sorted(extra)}')
        base, show, parse = BUILTINS[kind]
        checks = []
        if kind == 'integer':
            lo, hi = integer_bounds(schema)
            if lo is not None and hi is not None and 0 <= lo <= hi <= 4294967295:
                if lo:
                    checks.append(f'U32.is_ge(value, {lo})')
                if hi < 4294967295:
                    checks.append(f'U32.is_le(value, {hi})')
            else:
                base, show, parse = BUILTINS['string']
                checks.append('Url.integer(value)')
                if lo is not None:
                    checks.append(f'Url.integer_le("{lo}", value)')
                if hi is not None:
                    checks.append(f'Url.integer_le(value, "{hi}")')
        if kind == 'number':
            if schema.get('format') not in (None, 'double', 'float'):
                raise ValueError(f'{name}: unsupported number format')
            checks.append('Json.number_valid(value, 0)')
        if kind == 'string':
            if schema.get('format') not in (
                None,
                'uri',
                'uri-reference',
                'email',
                'uuid',
                'date-time',
                'date',
                'hostname',
                'ipv4',
                'ipv6',
                'password',
                'time',
                'duration',
                'uri-template',
                'regex',
                'currency',
                'decimal',
            ):
                raise ValueError(f'{name}: unsupported string format')
            for key, comparator in [('minLength', 'is_ge'), ('maxLength', 'is_le')]:
                if key in schema:
                    n = schema[key]
                    if type(n) is not int or n < 0:
                        raise ValueError(f'{name}: invalid {key}')
                    checks.append(f'Nat.{comparator}(String.length(value), {n}n)')
            if 'pattern' in schema:
                if schema['pattern'] != '^[a-z0-9]+(-[a-z0-9]+)*$':
                    raise ValueError(f'{name}: unsupported pattern {schema["pattern"]}')
                checks.append('Url.slug_chars(value, False{})')
            for excluded in excluded_strings(schema):
                checks.append(f'Bool.not(String.eq(value, {literal(excluded)}))')
        if segment and kind == 'string' and any(accepts(schema, s) for s in ('', '.', '..')):
            if 'enum' in schema:
                raise ValueError(f'{name}: enum includes a value that cannot be an HTTP path segment')
            # An unrefined string may still be used freely in the query or body.
            name = name + 'Segment'
            checks.append('Url.usable_segment(value)')
        if not named and not checks and 'enum' not in schema:
            return BUILTINS[kind]
        if name in self.types:
            if schema != self.types[name]:
                raise ValueError(f'Conflicting Bend type {name}')
            return name, f'encode_{name}', f'decode_{name}'
        self.types[name] = schema
        if 'enum' in schema:
            values = schema['enum']
            if (
                not isinstance(values, list)
                or not values
                or not all(isinstance(v, str) for v in values)
                or checks
            ):
                raise ValueError(f'{name}: unsupported empty or additionally constrained enum')
            if len(set(values)) != len(values):
                raise ValueError(f'{name}: duplicate enum value')
            self.enums[name] = values
            return name, f'encode_{name}', f'decode_{name}'
        else:
            condition = ' && '.join(checks) or 'True{}'
            lines = [
                f'def valid_{name}(+value: {base}) -> Bool:',
                f'  {condition}',
                f'\ntype {name} is Data:',
                f'  {name}{{value: {base}, -proof: Url.Proof(valid_{name}(value))}}',
                f'\ndef encode_{name}(v: {name}) -> String:',
                f'  {name}{{value, _}} = v',
                f'  {show}(value)',
                f'\ndef checked_{name}(value: {base}, proof: Maybe<&2, Url.Proof(valid_{name}(value))>) -> Result<&2, &2, String, {name}>:',
                '  match proof:',
                f'    case Some{{p}}: Done{{{name}{{value, p}}}}',
                f'    case None{{}}: Fail{{"Invalid {name}"}}',
                f'\ndef make_{name}(+value: {base}) -> Result<&2, &2, String, {name}>:',
                f'  checked_{name}(value, Url.witness(valid_{name}(value)))',
                f'\ndef decode_{name}(s: String) -> Result<&2, &2, String, {name}>:',
                f'  do Result<&2, &2, String, {name}>:',
                f'    value : {base} <- {parse}(s)',
                f'    make_{name}(value)',
            ]
        self.definitions[name] = '\n'.join(lines)
        return name, f'encode_{name}', f'decode_{name}'

    def parameters(self, items):
        result = {}
        for item in items:
            _, p = self.resolve(item)
            key = p['in'], p['name']
            if key in result:
                raise ValueError(f'Duplicate parameter {key}')
            result[key] = p
        return result

    def form_fields(self, op, spec):
        if 'requestBody' not in spec:
            return None, None
        _, body = self.resolve(spec['requestBody'])
        media = body['content'].get('application/x-www-form-urlencoded')
        if media is None:
            return None, None
        named, obj = self.schema(media['schema'])
        supported = METADATA | {'type', 'properties', 'required', 'additionalProperties'}
        if obj.get('type') != 'object' or obj.keys() - supported or media.get('encoding'):
            raise ValueError(f'{op}: unsupported form schema or encoding')
        properties = obj.get('properties', {})
        required = set(obj.get('required', []))
        additional = obj.get('additionalProperties', True)
        if required - properties.keys() or not isinstance(additional, bool):
            raise ValueError(f'{op}: unsupported additional or required form properties')
        form = []
        for key, schema in properties.items():
            name = (type_name(named) if named else op[:1].upper() + op[1:] + 'Body') + type_name(key)
            form.append(Parameter(key, self.codec(schema, name), key in required))
        return (None if additional else set(properties)), form

    def read_paths(self):
        ids, shapes = set(), set()
        patterns = []
        for path, item in self.doc['paths'].items():
            if not re.fullmatch(r'/(?:[A-Za-z0-9._~/-]|\{' + ID + r'\})*', path) or path.startswith('//'):
                raise ValueError(f'Unsupported route path {path!r}')
            segments = path.split('/')[1:]
            if any(('{' in s and not CAPTURE.fullmatch(s)) or s in ('.', '..') for s in segments):
                raise ValueError(f'Unsupported path segment in {path}')
            shape = CAPTURE.sub('{}', path)
            if shape in shapes:
                raise ValueError(f'Ambiguous route {path}')
            shapes.add(shape)
            _, item = self.resolve(item)
            common = self.parameters(item.get('parameters', []))
            for method, spec in item.items():
                if method not in METHODS:
                    continue
                op = identifier(spec['operationId'])
                if spec.get('security', self.doc.get('security')) not in (None, [], [{}]):
                    raise ValueError(f'{op}: unsupported OpenAPI security requirements')
                if spec.get('callbacks'):
                    raise ValueError(f'{op}: unsupported callbacks')
                if op in ids:
                    raise ValueError(f'Duplicate operationId {op}')
                ids.add(op)
                captures, query = {}, []
                schemas = {}
                for (location, key), param in (common | self.parameters(spec.get('parameters', []))).items():
                    if location not in ('path', 'query'):
                        raise ValueError(f'{op}: unsupported parameter location {location!r}')
                    if location == 'path':
                        symbol(key)
                    else:
                        identifier(key)
                    style = 'simple' if location == 'path' else 'form'
                    if param.get('style', style) != style or param.get('allowReserved') or 'content' in param:
                        raise ValueError(f'{op}: unsupported serialization of {key}')
                    codec = self.codec(
                        param['schema'],
                        op[0].upper() + op[1:] + type_name(key),
                        segment=location == 'path',
                    )
                    p = Parameter(key, codec, param.get('required', False))
                    if location == 'path':
                        if not p.required:
                            raise ValueError(f'{op}: path parameter {key} must be required')
                        captures[key] = p
                        schemas[key] = self.resolve(param['schema'])[1]
                    else:
                        query.append(p)
                holes = CAPTURE.findall(path)
                if set(holes) != captures.keys() or len(set(holes)) != len(holes):
                    raise ValueError(f'{op}: path parameters disagree with {path}')
                for other_path, other_schemas in patterns:
                    if path != other_path and overlap(path, schemas, other_path, other_schemas):
                        raise ValueError(f'Overlapping OpenAPI routes {path} and {other_path}')
                patterns.append((path, schemas))
                fields, form = self.form_fields(op, spec)
                operation = Operation(
                    op,
                    path,
                    [captures[n] for n in holes],
                    query,
                    fields,
                    form,
                    method.upper(),
                    'requestBody' in spec,
                )
                if form is not None:
                    _, body = self.resolve(spec['requestBody'])
                    named, _ = self.resolve(body['content']['application/x-www-form-urlencoded']['schema'])
                    if named:
                        operation.body_name = type_name(named)
                        self.bodies[operation.body_name] = operation.record(
                            'Body', form, closed=fields is not None, name=operation.body_name
                        )[1]
                self.operations[method.upper(), path] = operation
                self.server.add(operation, spec)

    def source(self, imports):
        chunks = [f'import {path} as {alias}' for alias, path in imports.items()]
        document = json.dumps(self.doc, ensure_ascii=False, allow_nan=False, separators=(',', ':'))
        # Bound literal depth in Bend's compiler for larger contracts.
        pieces = [literal(document[i : i + 256]) for i in range(0, len(document), 256)]
        chunks.append('def document_json() -> String:\n  String.join([' + ',\n    '.join(pieces) + '], "")')
        chunks.extend(self.definitions.values())
        chunks.extend(self.bodies.values())
        for op in self.operations.values():
            chunks.extend([op.source(), op.server_source()])
            if op.body_name:
                alias = op.name[0].upper() + op.name[1:] + 'Body'
                if alias != op.body_name:
                    # Keep the operation-specific constructor for existing consumers.
                    chunks.append(op.record('Body', op.form, closed=op.body_fields is not None)[1])
                    for p in op.form:
                        typ, encode, decode = p.codec
                        prop = p.name[:1].upper() + p.name[1:]
                        if typ == op.body_name + prop and typ != alias + prop:
                            old = alias + prop
                            chunks.extend(
                                [
                                    f'def {old}() -> Data:\n  {typ}',
                                    f'def encode_{old}(v: {typ}) -> String:\n  {encode}(v)',
                                    f'def decode_{old}(s: String) -> Result<&2, &2, String, {typ}>:\n  {decode}(s)',
                                ]
                            )
        gets = [op for op in self.operations.values() if op.method == 'GET']
        variants, cases, helpers = [], [], []
        for op in gets:
            name = 'To' + op.name[0].upper() + op.name[1:]
            params = [*op.captures, *op.query]
            fields = ', '.join(f'a{i}: {p.type}' for i, p in enumerate(params))
            args = ', '.join(f'a{i}' for i in range(len(params)))
            variants.append(f'  {name}{{{fields}}}')
            cases.append(f'    case {name}{{{args}}}: url_{op.name}({args})')
            helpers.append(f'def target_{op.name}({fields}) -> Destination:\n  {name}{{{args}}}')
        if gets:
            chunks.extend(
                [
                    'type Destination is Data:\n' + '\n'.join(variants),
                    'def location(target: Destination) -> String:\n  match target:\n' + '\n'.join(cases),
                    *helpers,
                ]
            )
        elif any(
            'Contract.redirect(' in expr for variants in self.server.families.values() for _, expr in variants
        ):
            raise ValueError('A 303 redirect needs a GET destination in the contract')
        chunks.extend(self.server.source())
        chunks.extend(self.server.bindings())
        generated = '\n'.join(chunks[1:])
        reserved = [
            tag
            for block in re.findall(r'^type [^\n]+\n((?:  [^\n]*\n?)+)', generated, re.M)
            for tag in re.findall(r'^  ([A-Za-z_][A-Za-z_0-9]*)\{', block, re.M)
        ]
        candidates = {
            name: [type_name(v) if v else 'EmptyValue' for v in values] for name, values in self.enums.items()
        }
        counts = Counter(reserved)
        for tags in candidates.values():
            counts.update(tags)
        for name, values in self.enums.items():
            tags = []
            for v, tag in zip(values, candidates[name]):
                if counts[tag] > 1 or tag.startswith('BwfEnum_'):
                    tag = 'BwfEnum_' + name.encode().hex() + '_' + v.encode().hex()
                    while tag in reserved:
                        tag += '_'
                tags.append(tag)
            chunks.insert(len(imports) + 1, '\n'.join(enum_definition(name, tags, values)))
        # An operation, a component and a generated helper share a Bend namespace.
        symbols = re.findall(r'^(?:def|type) ([A-Za-z_][A-Za-z_0-9]*)', '\n'.join(chunks), re.M)
        duplicates = [sym for sym, n in Counter(symbols).items() if n > 1]
        if duplicates or len(set(reserved)) != len(reserved):
            raise ValueError(f'Conflicting generated Bend declarations: {duplicates or "constructor"}')
        return 'import Base\n' + '\n\n'.join(chunks) + '\n'
