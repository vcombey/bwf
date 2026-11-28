"""Generate response types and the exhaustive, method-aware server bindings."""

import json
import re
from openapi_schema import identifier, type_name, nullable_branch


def title(name):
    return name[:1].upper() + name[1:]


class Server:
    def __init__(self, contract):
        self.contract = contract
        self.json_types = {}
        self.json_shapes = {}
        self.json_decoders = {}
        self.json_inputs = {}
        self.families = {}
        self.actions = {}
        self.encoders = {}
        self.readers = {}

    def alternatives(self, schema):
        # Disjoint JSON wire kinds determine the variant for both oneOf and anyOf.
        constructors = {
            'object': 'Obj',
            'array': 'Arr',
            'string': 'Str',
            'integer': 'Number',
            'number': 'Number',
            'boolean': 'Boolean',
            'null': 'Null',
        }
        if set(schema) == {'type'} and isinstance(schema['type'], list):
            choices = [{'type': kind} for kind in schema['type']]
        elif set(schema) in ({'oneOf'}, {'anyOf'}):
            choices = next(iter(schema.values()))
        else:
            return []
        found = {}
        for choice in choices:
            _, shape = self.contract.schema(choice)
            kind = shape.get('type')
            wire = constructors.get(kind) if isinstance(kind, str) else None
            if not wire or wire in found:
                raise ValueError('Union has overlapping or unresolved JSON wire types')
            found[wire] = choice
        if not found:
            raise ValueError('Empty JSON type union')
        return list(found.items())

    def json_value(self, raw, default, ancestors=()):
        named, schema = self.contract.schema(raw)
        name = type_name(named) if named else default
        if name in ancestors:
            raise ValueError(f'Recursive JSON response schema {name} is unsupported')
        if name in self.json_shapes and self.json_shapes[name] != schema:
            raise ValueError(f'Conflicting JSON type {name}')
        self.json_shapes[name] = schema
        if name not in self.encoders:
            self.encoders[name] = self.build_encoder(name, schema, raw, ancestors + (name,))
        return self.encoders[name]

    def build_encoder(self, name, schema, raw, ancestors):
        encode = 'json_' + name
        if not schema:
            return 'Json.Json', 'value => value'
        nullable, inner = nullable_branch(schema)
        if nullable:
            item, writer = self.json_value(inner, name + 'Value', ancestors)
            typ = f'Maybe<&2, {item}>'
            self.json_types[encode] = (
                f'def {encode}(v: {typ}) -> Json.Json:\n  Contract.json_nullable(~{item}, ~({writer}), v)'
            )
            return typ, encode
        if inner != schema:
            return self.json_value(inner, name + 'Value', ancestors)
        kind = schema.get('type')
        variants = self.alternatives(schema)
        if variants:
            fields, cases = [], []
            for wire, choice in variants:
                tag = name + 'As' + wire
                item, writer = self.json_value(choice, tag + 'Value', ancestors)
                fields.append(f'  {tag}{{value: {item}}}')
                cases.append(f'    case {tag}{{v}}: ({writer})(v)')
            self.json_types[encode] = '\n'.join(
                [
                    f'type {name} is Data:',
                    *fields,
                    '',
                    f'def {encode}(v: {name}) -> Json.Json:',
                    '  match v:',
                    *cases,
                ]
            )
            return name, encode
        if kind == 'null' and set(schema) == {'type'}:
            return 'Unit', 'Contract.json_null'
        keys = schema.keys() - {'type', 'description', 'title', 'examples', 'example', 'default', 'deprecated'}
        if kind in ('string', 'boolean', 'integer', 'number'):
            bend, show, _ = self.contract.codec(raw, name)
            ctor = {'string': 'Str', 'boolean': 'Boolean', 'integer': 'Number', 'number': 'Number'}[kind]
            payload = 'v' if kind == 'boolean' and bend == 'Bool' else f'{show}(v)'
            if kind == 'boolean' and bend != 'Bool':
                payload = f'String.eq({show}(v), "true")'
            self.json_types[encode] = f'def {encode}(v: {bend}) -> Json.Json:\n  Json.{ctor}{{{payload}}}'
            return bend, encode
        if kind == 'array' and keys == {'items'}:
            item, codec = self.json_value(schema['items'], name + 'Item', ancestors)
            bend = f'List<&2, {item}>'
            self.json_types[encode] = (
                f'def {encode}(rows: {bend}) -> Json.Json:\n  Json.Arr{{Contract.json_items(~{item}, ~({codec}), rows)}}'
            )
            return bend, encode
        if kind != 'object' or keys - {'properties', 'required', 'additionalProperties'}:
            raise ValueError(f'{name}: unsupported JSON schema (type={kind!r}, keywords={sorted(keys)})')
        props = schema.get('properties', {})
        required = set(schema.get('required', []))
        additional = schema.get('additionalProperties', True)
        if not props and not required and additional is not False:
            item, codec = self.json_value({} if additional is True else additional, name + 'Entry', ancestors)
            typ = f'List<&2, Sigma<&2, &2, String, _ => {item}>>'
            self.json_types[encode] = (
                f'def {encode}(v: {typ}) -> Json.Json:\n  Json.Obj{{Contract.map_pairs(~{item}, ~({codec}), v)}}'
            )
            return typ, encode
        if required - props.keys() or not isinstance(schema.get('additionalProperties', True), bool):
            raise ValueError(f'{name}: unsupported JSON object properties')
        fields, pairs, extras = [], [], []
        for i, (key, value) in enumerate(props.items()):
            label = identifier(key)
            typ, fn = self.json_value(value, name + type_name(key), ancestors)
            if key in required:
                fields.append(f'{label}: {typ}')
                pairs.append(f'({json.dumps(key, ensure_ascii=False)}, ({fn})(v{i}))')
            else:
                fields.append(f'{label}: Maybe<&2, {typ}>')
                extras.append(
                    f'Contract.optional_field(~{typ}, ~({fn}), {json.dumps(key, ensure_ascii=False)}, v{i})'
                )
        pairs = '[' + ', '.join(pairs) + ']'
        for opt in extras:
            pairs = f'List.append(&2, Sigma<&2, &2, String, _ => Json.Json>, {pairs}, {opt})'
        binds = ', '.join(f'v{i}' for i in range(len(fields)))
        self.json_types[encode] = (
            f'type {name} is Data:\n  {name}{{{", ".join(fields)}}}\n\n'
            f'def {encode}(row: {name}) -> Json.Json:\n  {name}{{{binds}}} = row\n  Json.Obj{{{pairs}}}'
        )
        return name, encode

    def json_reader(self, raw, default):
        named, schema = self.contract.schema(raw)
        name = type_name(named) if named else default
        if name in self.readers:
            return self.readers[name]
        self.readers[name] = self.build_reader(raw, default, name, schema)
        return self.readers[name]

    def build_reader(self, raw, default, name, schema):
        typ, _ = self.json_value(raw, default)
        if not schema:
            return typ, 'Contract.json_identity'
        fn = 'read_json_' + name
        lines = [f'def {fn}(value: Json.Json) -> Result<&2, &2, String, {typ}>:']
        nullable, inner = nullable_branch(schema)
        kind = schema.get('type')
        if nullable:
            item, reader = self.json_reader(inner, name + 'Value')
            lines.append(f'  Contract.read_nullable(~{item}, ~{reader}, value)')
        elif inner != schema:
            return self.json_reader(inner, name + 'Value')
        elif variants := self.alternatives(schema):
            lines.append('  match value:')
            for wire, choice in variants:
                tag = name + 'As' + wire
                item, read = self.json_reader(choice, tag + 'Value')
                pattern = '{}' if wire == 'Null' else '{v}'
                lines.append(
                    f'    case Json.{wire}{pattern}: Result.map(&2, &2, String, {item}, {typ}, x => {tag}{{x}}, {read}(Json.{wire}{pattern}))'
                )
            if len(variants) < 6:
                lines.append('    case _: Fail{"Unexpected JSON union variant"}')
        elif kind == 'null':
            return 'Unit', 'Contract.read_null'
        elif kind in ('integer', 'number', 'boolean', 'string'):
            _, _, decode = self.contract.codec(raw, name)
            extract = {
                'integer': 'Contract.json_number',
                'number': 'Contract.json_number',
                'boolean': 'Contract.json_boolean',
                'string': 'Json.string',
            }[kind]
            lines.extend(
                [
                    f'  do Result<&2, &2, String, {typ}>:',
                    f'    text : String <- {extract}(value)',
                    f'    {decode}(text)',
                ]
            )
        elif kind == 'array':
            item, read = self.json_reader(schema['items'], name + 'Item')
            lines.append(f'  Contract.read_array(~{item}, ~{read}, value)')
        elif not schema.get('properties') and schema.get('additionalProperties', True) is not False:
            additional = schema.get('additionalProperties', True)
            item, read = self.json_reader({} if additional is True else additional, name + 'Entry')
            lines.append(f'  Contract.read_map(~{item}, ~{read}, value)')
        else:
            properties = schema.get('properties', {})
            required = schema.get('required', [])
            keys = ', '.join(json.dumps(key, ensure_ascii=False) for key in properties)
            closed = 'True{}' if schema.get('additionalProperties') is False else 'False{}'
            lines.extend(
                [
                    '  +obj = value',
                    f'  do Result<&2, &2, String, {typ}>:',
                    f'    checked : Unit <- Contract.check_object(obj, [{keys}], {closed})',
                ]
            )
            for i, (key, prop) in enumerate(properties.items()):
                item, read = self.json_reader(prop, name + type_name(key))
                field = f'Json.field(obj, {json.dumps(key, ensure_ascii=False)})'
                if key in required:
                    lines.append(
                        f'    v{i} : {item} <- Contract.required_json(~{item}, ~{read}, {json.dumps(key, ensure_ascii=False)}, {field})'
                    )
                else:
                    lines.append(
                        f'    v{i} : Maybe<&2, {item}> <- Contract.optional_json(~{item}, ~{read}, {field})'
                    )
            lines.append(f'    return {typ}{{' + ', '.join(f'v{i}' for i in range(len(properties))) + '}')
        self.json_decoders[fn] = '\n'.join(lines)
        return typ, fn

    def add(self, op, spec):
        family = spec.get('x-bwf-response-type', title(op.name))
        if identifier(family) != family:
            raise ValueError(f'Invalid response type {family}')
        access = spec.get('x-bwf-access', 'session' if op.form is not None else 'public')
        if access not in ('public', 'session', 'signed-in', 'visitor') or (
            op.form is not None and access not in ('session', 'signed-in')
        ):
            raise ValueError(f'{op.name}: unsupported x-bwf-access {access}')
        if op.has_request_body:
            _, body = self.contract.resolve(spec['requestBody'])
            media = body['content']
            if len(media) != 1:
                raise ValueError(f'{op.name}: supply one request media type')
            if op.form is None:
                if 'application/json' not in media or access == 'visitor':
                    raise ValueError(f'{op.name}: unsupported request media type or access policy')
                typ, reader = self.json_reader(media['application/json']['schema'], title(op.name) + 'Input')
                self.json_inputs[op.name] = typ, reader, body.get('required', False)
        htmx = spec.get('x-bwf-htmx', False)
        if not isinstance(htmx, bool):
            raise ValueError(f'{op.name}: x-bwf-htmx must be a boolean')
        variants = []
        for code, response in sorted(spec['responses'].items(), key=lambda item: str(item[0])):
            if not re.fullmatch(r'[1-5][0-9]{2}', str(code)):
                raise ValueError(f'{op.name}: unsupported HTTP response {code}')
            _, response = self.contract.resolve(response)
            code = int(code)
            tag = family + str(code)
            content = response.get('content', {})
            headers = response.get('headers', {})
            redirect = code == 303 and 'Location' in headers
            if headers.keys() - ({'Location'} if redirect else set()):
                raise ValueError(f'{op.name}: unsupported response headers')
            media = next(iter(content), None)
            if len(content) > 1 or (redirect and content):
                raise ValueError(f'{op.name}: unsupported response content alternatives')
            if redirect:
                fields, result = (
                    'target: Contract.Redirect<Destination>',
                    'Contract.redirect(~Destination, ~location, v)',
                )
            elif media is None:
                fields, result = '', f'Contract.empty({code})'
            elif media == 'application/json':
                typ, encoder = self.json_value(content[media]['schema'], family + str(code) + 'Payload')
                fields, result = f'value: {typ}', f'Contract.json({code}, ({encoder})(v))'
            elif media in ('text/html', 'text/plain') and self.contract.resolve(content[media]['schema'])[
                1
            ] == {'type': 'string'}:
                if media == 'text/html':
                    if htmx:
                        fragment = 'Controller.render_fragment(body)'
                        if code != 200:
                            fragment = f'Controller.WithStatus{{{code}, {fragment}}}'
                        variants.append((f'  {tag}Fragment{{body: Html.Html}}',
                                         f'    case {tag}Fragment{{body}}: IO.pure(Controller.Response, {fragment})'))
                    fields, result = 'title: String, body: Html.Html', (
                        'Controller.render(name, body)'
                        if code == 200
                        else f'Controller.WithStatus{{{code}, Controller.render(name, body)}}'
                    )
                else:
                    fields, result = 'text: String', f'Controller.text({code}, v)'
            else:
                raise ValueError(f'{op.name}: unsupported response media or schema {media!r}')
            args = 'name, body' if media == 'text/html' else 'v' if fields else ''
            expr = result if redirect else f'IO.pure(Controller.Response, {result})'
            variants.append((f'  {tag}{{{fields}}}', f'    case {tag}{{{args}}}: {expr}'))
        if not variants:
            raise ValueError(f'{op.name}: responses cannot be empty')
        if family in self.families and self.families[family] != variants:
            raise ValueError(f'Conflicting response type {family}')
        self.families[family] = variants
        self.actions[op.name] = (op, family + 'Response', access, htmx)

    def bindings(self):
        fields, endpoints, adapters = [], [], []
        for op, reply, access, htmx in self.actions.values():
            name = title(op.name)
            ctx = {
                'public': 'Controller.Config',
                'visitor': 'Contract.Visitor',
                'session': 'Controller.Context',
                'signed-in': 'Controller.SignedIn',
            }[access]
            group = []
            args = ['config' if access == 'public' else 'context']
            types = [ctx]
            if htmx:
                types.append('Bool')
                args.append('fragment')
            for i, capture in enumerate(op.captures):
                types.append(capture.type)
                args.append(f'v{i}')
            if op.query:
                types.append(name + 'Query')
                args.append('query')
            if op.form:
                types.append(op.body_name or name + 'Body')
                args.append('body')
            json_input = self.json_inputs.get(op.name)
            if json_input:
                typ, reader, required = json_input
                types.append(typ if required else f'Maybe<&2, {typ}>')
                args.append('body')
            signature = ' -> '.join([*types, f'IO({reply})'])
            fields.append((f'On{name}', signature))
            path_type = name + 'Path' if op.captures else 'Unit'
            expr = f"Contract.finish(~{reply}, handler({', '.join(args)}), render_{reply})"
            if json_input:
                wrapper = 'read_body' if required else 'read_optional_body'
                decoded_type = types[-1]
                expr = f'Contract.decoded(~{decoded_type}, Contract.{wrapper}(~{typ}, ~{reader}, wire), 400, body => {expr})'
            if op.form is not None:
                body = op.body_name or name + 'Body'
                expr = f'Contract.decoded(~{body}, decode_{body}(fields), 422, body => {expr})'
                if access == 'signed-in':
                    expr = f'Controller.require_user(session, context => {expr})'
                session = 'session' if access == 'signed-in' else 'context'
                expr = f'Controller.with_form(config, wire, {session} => fields => {expr})'
            elif json_input and access in ('session', 'signed-in'):
                if access == 'signed-in':
                    expr = f'Controller.require_user(session, context => {expr})'
                session = 'session' if access == 'signed-in' else 'context'
                expr = f'Contract.json_session(config, wire, {session} => {expr})'
            elif access in ('visitor', 'session', 'signed-in'):
                with_ctx = {
                    'visitor': 'Contract.with_visitor',
                    'session': 'Controller.with_session',
                    'signed-in': 'Controller.with_user',
                }[access]
                expr = f'{with_ctx}(config, wire, context => {expr})'
            if op.query:
                expr = f'Contract.decoded(~{name}Query, decode_{name}Query(Http.request_query(wire)), 400, query => {expr})'
            if op.captures:
                group.append(f"  {path_type}{{{', '.join(f'v{i}' for i in range(len(op.captures)))}}} = path")
            group.append('  +wire = request')
            if htmx:
                group.append('  +fragment = Contract.fragment_requested(wire)')
                expr = f'Contract.htmx_response(fragment, {expr})'
            group.append('  ' + expr)
            adapters.append(
                f'def run_{op.name}(handler: {signature}, config: Controller.Config, path: {path_type}, request: Http.Request) -> IO(Controller.Response):\n'
                + '\n'.join(group)
            )
            endpoints.append(
                f'Router.bind_runtime(~{path_type}, route_{op.name}(), run_{op.name}(handler(On{name}{{}})))'
            )
        if not fields:
            return []
        return [
            *adapters,
            'type Operation is Data:\n' + '\n'.join(f'  {tag}{{}}' for tag, _ in fields),
            'def Handler(op: Operation) -> Type:\n  match op:\n'
            + '\n'.join(f'    case {tag}{{}}: {signature}' for tag, signature in fields),
            'def mount(~handler: @op: Operation -> Handler(op)) -> List<&1, Router.Endpoint>:\n  ['
            + ',\n   '.join(endpoints)
            + ']',
        ]

    def source(self):
        chunks = [*self.json_types.values(), *self.json_decoders.values()]
        for family, variants in self.families.items():
            name = family + 'Response'
            chunks.append(f'type {name} is Data:\n' + '\n'.join(field for field, _ in variants))
            chunks.append(
                f'def render_{name}(response: {name}) -> IO(Controller.Response):\n  match response:\n'
                + '\n'.join(branch for _, branch in variants)
            )
        return chunks
