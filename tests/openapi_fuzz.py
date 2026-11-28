"""Seeded OpenAPI generation and Bend codec property tests (offline)."""

import argparse
from dataclasses import dataclass
from decimal import Decimal
import json
import os
from pathlib import Path
import random
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from bsx import bend_source
from openapi_routes import Contract, load_document

STRINGS = ['', 'a/b~', 'on', 'é🙂', '"\\\n', 'null']
FIELDS = ['name', 'line-1', 'type', 'bwf_name', 'é', 'x/y', 'a~b']
INTEGERS = [-(2**63), -123, 0, 2**53 + 1, 2**63 - 1]
REJECT = object()


@dataclass(frozen=True)
class ExpectedJson:
    text: str


def decoded_json(text):
    # Tag numbers to distinguish true from 1; Decimal keeps precision beyond binary64.
    def number(token):
        return ('number', Decimal(token))

    return json.loads(text, parse_int=number, parse_float=number)


def specimen(rng, depth):
    kind = rng.choice(
        ['null', 'string', 'enum', 'integer', 'boolean', 'number']
        + (['array', 'map', 'record', 'nullable'] if depth else [])
    )
    if kind == 'array':
        item, value = specimen(rng, depth - 1)
        return {'type': 'array', 'items': item}, [value] * rng.randrange(1, 4)
    if kind == 'map':
        item, value = specimen(rng, depth - 1)
        return {'type': 'object', 'additionalProperties': item}, {rng.choice(FIELDS): value}
    if kind == 'record':
        fields = rng.sample(FIELDS, 3)
        items = [specimen(rng, depth - 1) for _ in fields]
        return (
            {
                'type': 'object',
                'additionalProperties': False,
                'required': [fields[0]],
                'properties': {key: item for key, (item, _) in zip(fields, items)},
            },
            {key: val for key, (_, val) in zip(fields, items) if key == fields[0] or rng.randrange(2)},
        )
    if kind == 'nullable':
        schema, value = specimen(rng, depth - 1)
        if isinstance(schema.get('type'), str) and schema['type'] != 'null' and 'enum' not in schema:
            return dict(schema, type=[schema['type'], 'null']), rng.choice([value, None])
        return schema, value
    if kind == 'enum':
        return {'type': 'string', 'enum': ['on', 'off', 'in-progress', '+1']}, rng.choice(
            ['on', 'off', 'in-progress', '+1']
        )
    if kind == 'integer':
        return {'type': 'integer', 'format': 'int64'}, rng.choice(INTEGERS)
    values = {'boolean': [True, False], 'string': STRINGS, 'null': [None], 'number': [-12.75, 1e-30, 9.5e125]}
    return {'type': kind}, rng.choice(values[kind])


def accepts_value(schema, value):
    """Small independent oracle for the vocabulary produced by specimen()."""
    if 'oneOf' in schema:
        return sum(accepts_value(branch, value) for branch in schema['oneOf']) == 1
    if 'enum' in schema and not any(type(value) is type(v) and v == value for v in schema['enum']):
        return False
    kinds = schema.get('type')
    if isinstance(kinds, list):
        return any(accepts_value(dict(schema, type=k), value) for k in kinds)
    if kinds == 'object':
        if not isinstance(value, dict) or not set(schema.get('required', [])) <= value.keys():
            return False
        props = schema.get('properties', {})
        additional = schema.get('additionalProperties', True)
        return all(
            (
                accepts_value(props[k], v)
                if k in props
                else (additional if isinstance(additional, bool) else accepts_value(additional, v))
            )
            for k, v in value.items()
        )
    if kinds == 'array':
        return isinstance(value, list) and all(accepts_value(schema['items'], v) for v in value)
    if kinds == 'integer':
        return type(value) is int and (schema.get('format') != 'int64' or -(2**63) <= value < 2**63)
    return {
        'null': value is None,
        'boolean': type(value) is bool,
        'string': isinstance(value, str),
        'number': type(value) in (int, float),
    }[kinds]


def random_cases(index, schema, rng):
    values = [
        None,
        True,
        False,
        rng.choice(STRINGS),
        rng.choice(INTEGERS),
        rng.randint(-100, 100) + 0.125,
        {},
        [],
        {'on': None},
        {'on': True},
        [rng.choice(STRINGS)],
        {'line-1': rng.choice(STRINGS)},
        rng.randint(-(2**70), 2**70),
    ]
    rng.shuffle(values)
    for value in values:
        envelope = {'payload': value}
        yield index, json.dumps(envelope), envelope if accepts_value(schema, value) else REJECT


def document(schemas, version='3.1.0'):
    refs = [
        {
            'type': 'object',
            'properties': {
                'payload': {'$ref': '#/components/schemas/' + name.replace('~', '~0').replace('/', '~1')}
            },
        }
        for name in schemas
    ]
    paths = {}
    components = dict(schemas)
    for i, schema in enumerate(refs):
        schema['required'] = ['payload']
        envelope = f'TestEnvelope{i}'
        components[envelope] = schema
        media = {'application/json': {'schema': {'$ref': '#/components/schemas/' + envelope}}}
        paths['/r' + str(i)] = {
            'post': {
                'operationId': 'test/codec-' + str(i),
                'requestBody': {'required': True, 'content': media},
                'responses': {'200': {'description': 'OK', 'content': media}},
            }
        }
    return {
        'openapi': version,
        'info': {'title': 'Codec properties', 'version': '1'},
        'paths': paths,
        'components': {'schemas': components},
    }


def test_directory():
    parent = ROOT / 'build/openapi-tests'
    parent.mkdir(parents=True, exist_ok=True)
    return TemporaryDirectory(dir=parent)


def run_bend(directory, doc, cases, seed):
    # One endpoint exercises all codecs in a batch. Keep the submitted JSON textual
    # so duplicate keys survive until they reach the real decoder.
    fields = {f'v{i}': {'$ref': f'#/components/schemas/TestEnvelope{i}'} for i in range(len(doc['paths']))}
    doc['components']['schemas']['Batch'] = {
        'type': 'object',
        'additionalProperties': False,
        'properties': fields,
    }
    post = next(iter(doc['paths'].values()))['post']
    media = {'application/json': {'schema': {'$ref': '#/components/schemas/Batch'}}}
    post['requestBody']['content'] = media
    post['responses']['200']['content'] = media
    doc['paths'] = {'/probe': {'post': post}}
    (directory / 'api.json').write_text(json.dumps(doc, ensure_ascii=False))
    entry = directory / 'Probe.bend'
    entry.write_text(
        '''import Base
import ./api.json as Api
import ../../../libs/json/Json.bend as Json

def read(raw: String) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    value : Json.Json <- Json.parse(raw)
    row : Api.Batch <- Api.read_json_Batch(value)
    Json.render(Api.json_Batch(row))

def check_rows(rows: List<&2, String>) -> IO(Unit):
  match rows:
    case raw <> rest:
      do IO<Unit>:
        IO.print(Result.default(&2, &2, String, String, read(raw), "!"))
        check_rows(rest)
    case Nil{}: IO.pure(Unit, Unit{})

def main() -> IO(Unit):
  do IO<Unit>:
    raw : String <- IO.try(String, IO.get_env("BWF_OPENAPI_CASES"))
    check_rows(String.split(raw, '\\n'))
'''
    )
    with bend_source(entry, None, {}) as staged:
        records = '\n'.join('{"v' + str(i) + '":' + raw + '}' for i, raw, _ in cases)
        result = subprocess.run(
            ['bend', staged],
            env=dict(os.environ, BWF_OPENAPI_CASES=records),
            capture_output=True,
            text=True,
            timeout=420,
        )
    assert result.returncode == 0, result.stdout + result.stderr
    answers = result.stdout.splitlines()
    assert len(answers) == len(cases), (len(cases), answers[:8], result.stderr)
    for (i, raw, want), got in zip(cases, answers, strict=True):
        if want is REJECT:
            assert got == '!', (seed, i, raw, got)
        else:
            expected = want.text if isinstance(want, ExpectedJson) else json.dumps(want)
            assert got != '!' and decoded_json(got) == {f'v{i}': decoded_json(expected)}, (seed, i, raw, got)


def cases_for(i, value):
    wire = {'payload': value}
    return [
        (i, json.dumps(wire, ensure_ascii=False), wire),
        (i, '{}', REJECT),
        (i, '[]', REJECT),
        (i, '{"payload":0,"payload":0}', REJECT),
    ]


def route_templates(rng, rounds):
    path = '/articles/{id}'
    names = ['page', 'sort-by', 'order', 'filter', 'active']
    spec = {
        'operationId': 'articles/show',
        'parameters': [
            {'in': 'path', 'name': 'id', 'required': True, 'schema': {'type': 'integer', 'format': 'int64'}}
        ],
        'responses': {'200': {'description': 'OK'}},
    }
    for index, name in enumerate(names):
        spec['parameters'].append(
            {
                'in': 'query',
                'name': name,
                'required': index == 0,
                'schema': {'type': 'boolean' if name == 'active' else 'string'},
            }
        )
    doc = {'openapi': '3.1.0', 'info': {'title': 'Routes', 'version': '1'}, 'paths': {path: {'get': spec}}}
    op = Contract.from_document(doc).operations['GET', path]
    for _ in range(rounds):
        keys = [k for k in names if k == 'page' or rng.randrange(2)]
        rng.shuffle(keys)
        bindings = {k: 'value' + str(rng.randrange(1000)) for k in keys}
        query = '&'.join(k + '={' + bindings[k] + '}' for k in keys)
        target = op.call('Api', path + '?' + query)
        assert (
            target
            == f'Api.url_{op.name}(' + ', '.join(['id'] + [bindings.get(k, 'None{}') for k in names]) + ')'
        )
        for bad in [query + '&page={again}', query + '&unknown={missing}']:
            try:
                op.call('Api', path + '?' + bad)
            except ValueError:
                continue
            raise AssertionError(bad)
    print(f'PASS {rounds} shuffled URL templates and {2*rounds} invalid variants', flush=True)


def rejected_contracts():
    cases = [
        ({'oneOf': [{'type': 'number'}, {'type': 'integer'}]}, 'overlapping'),
        ({'anyOf': [{'type': 'object', 'properties': {}}, {'type': 'object'}]}, 'overlapping'),
        ({'type': 'number', 'multipleOf': 0.01}, 'keywords'),
        ({'type': 'array', 'items': {'type': 'string'}, 'uniqueItems': True}, 'unsupported JSON'),
        (
            {
                'type': 'object',
                'properties': {'foo': {'type': 'string'}},
                'additionalProperties': {'type': 'integer'},
            },
            'object properties',
        ),
        ({'type': 'string', 'pattern': '^abc$'}, 'unsupported pattern'),
        ({'$ref': '#/components/schemas/S'}, 'circular'),
        ({'type': 'array', 'items': {'$ref': '#/components/schemas/S'}}, 'Recursive'),
        ({'type': 'string', 'readOnly': True}, 'keywords'),
        ({'type': ['null', 'string'], 'enum': [None], 'not': {'type': 'null'}}, 'unsupported JSON'),
        ({'$ref': 'https://example.org/schema'}, 'reference'),
    ]
    for schema, reason in cases:
        try:
            Contract.from_document(document({'S': schema})).source({})
        except ValueError as error:
            assert reason in str(error), (schema, error)
        else:
            raise AssertionError(schema)
    yaml = load_document(Path('settings.yaml'), 'on: off\nactive: true\nstamp: 2026-01-31\n')
    assert yaml == {'on': 'off', 'active': True, 'stamp': '2026-01-31'}
    assert load_document(Path('n.yaml'), '[010, 0o10, 0x10, 1e3]') == [10, 8, 16, 1000.0]
    print(f'PASS {len(cases)} explicit rejection cases and YAML scalar regression', flush=True)


def run(seed, count, runtime, generate_only=False):
    rejected_contracts()
    route_templates(random.Random(seed), count)
    rng = random.Random(seed)
    compiled = []
    if count < 1 or not 0 <= runtime <= count:
        raise ValueError("Expected at least one schema and a Bend sample within that count")
    for i in range(count):
        schema, value = specimen(rng, 4)
        name = rng.choice(FIELDS) + '/model~' + str(i)
        doc = document({name: schema})
        source = Contract.from_document(doc).source({})
        assert 'def read_json_' in source and 'def json_' in source
        if i < runtime:
            compiled.append((name, schema, value))
    if generate_only:
        print(f'PASS seed={seed}: {count} generated contracts', flush=True)
        return
    fixed = [
        ('int64', {'type': 'integer', 'format': 'int64'}, INTEGERS, [-(2**63) - 1, 2**63, True, '1']),
        ('unbounded', {'type': 'integer'}, [10**100, -(10**100)], ['2', False]),
        (
            'wire-map',
            {'type': 'object', 'additionalProperties': {'type': ['string', 'null']}},
            [{'é': 'on', 'x/y': None}, {}],
            [{'bad': False}, []],
        ),
        ('free-map', {'type': 'object'}, [{'a': [42, None, {}]}, {}], [None, []]),
        (
            'opt',
            {
                'type': 'object',
                'additionalProperties': False,
                'properties': {'on': {'type': ['boolean', 'null']}},
            },
            [{}, {'on': None}, {'on': False}],
            [{'on': 1}, {'off': False}],
        ),
        (
            'sum',
            {'oneOf': [{'type': 'integer', 'format': 'int64'}, {'type': 'string'}]},
            [-(2**63), '-17'],
            [True, {}, 2**63],
        ),
        ('scalar-union', {'type': ['string', 'boolean', 'null']}, ['off', True, None], [1, {}]),
        (
            'String',
            {'type': 'string', 'enum': ['true', 'None', 'unit', 'on']},
            ['true', 'None', 'unit', 'on'],
            [False],
        ),
        ('only-null', {'type': 'null'}, [None], [0, False]),
        ('decimal', {'type': 'number'}, [1e200, -0.25, 2**53 + 1], ['1', True]),
        ('one', {'oneOf': [{'type': 'string'}, {'type': 'null'}]}, ['x', None], [{}]),
        (
            'enum',
            {'type': ['string', 'null'], 'enum': ['on', 'in-progress', None]},
            ['on', None, 'in-progress'],
            ['off', True],
        ),
    ]
    compiled.extend((name, schema, good[0]) for name, schema, good, _ in fixed)
    by_name = {name: (good, bad) for name, _, good, bad in fixed}
    total = 0
    for offset in range(0, len(compiled), 3):
        batch = compiled[offset : offset + 3]
        cases = []
        for i, (name, schema, value) in enumerate(batch):
            cases.extend(cases_for(i, value))
            cases.extend(random_cases(i, schema, rng))
            good, bad = by_name.get(name, ([], []))
            for v in good:
                cases.append((i, json.dumps({'payload': v}), {'payload': v}))
            if name == 'decimal':
                for token in ('1.0000000000000000000000000000001', '-1e-3000', '1e+3000'):
                    wire = '{"payload":' + token + '}'
                    cases.append((i, wire, ExpectedJson(wire)))
            for v in bad:
                cases.append((i, json.dumps({'payload': v}), REJECT))
        with test_directory() as folder:
            run_bend(Path(folder), document({n: s for n, s, _ in batch}), cases, seed)
        total += len(cases)
        print(f"  Bend checked {offset + len(batch)}/{len(compiled)} codec pairs", flush=True)
    print(
        f'PASS seed={seed}: {count} generated contracts, {len(compiled)} Bend codec pairs, {total} runtime cases',
        flush=True,
    )


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1729)
    parser.add_argument('--schemas', type=int, default=128)
    parser.add_argument('--bend-schemas', '--native', dest='bend_schemas', type=int, default=5)
    parser.add_argument(
        '--generate-only', action='store_true', help='Only run generation, rejection and URL-template checks'
    )
    args = parser.parse_args()
    run(args.seed, args.schemas, 0 if args.generate_only else args.bend_schemas, args.generate_only)
