"""Inventory whole documents, individual operations and referenced component schemas offline."""

import argparse
from collections import Counter
import json
from pathlib import Path
import re
import sys

sys.path.append(str(Path(__file__).resolve().parents[1] / 'scripts'))
import openapi_routes as routes


def inventory(path):
    document = json.loads(path.read_text())
    components = document.get('components', {})
    base = {k: v for k, v in document.items() if k not in ('paths', 'webhooks')}
    results = {}

    def assess(label, doc):
        try:
            # Keep references in the original component graph, without re-parsing a large file per operation.
            contract = routes.Contract.from_document(doc)
            contract.doc = {'openapi': doc['openapi']}  # The embedded copy is irrelevant to this inventory.
            contract.source({})
            results[label] = 'generated'
        except ValueError as error:
            results[label] = str(error)

    assess('document', document)
    for path_key, item in document.get('paths', {}).items():
        common = {k: v for k, v in item.items() if k not in routes.METHODS}
        for method in routes.METHODS.intersection(item):
            assess(
                f'{method.upper()} {path_key}', dict(base, paths={path_key: {**common, method: item[method]}})
            )
            if item[method].get('security', base.get('security')):
                op = dict(item[method], security=[])
                assess(
                    f'wire {method.upper()} {path_key}', dict(base, paths={path_key: {**common, method: op}})
                )
            else:
                results[f'wire {method.upper()} {path_key}'] = results[f'{method.upper()} {path_key}']

    for name in components.get('schemas', {}):
        ref = {'$ref': '#/components/schemas/' + name.replace('~', '~0').replace('/', '~1')}
        media = {'application/json': {'schema': ref}}
        probe = {
            'operationId': 'probe',
            'requestBody': {'required': True, 'content': media},
            'responses': {'200': {'description': 'OK', 'content': media}},
        }
        assess(
            'schema ' + name,
            {
                'info': document['info'],
                'openapi': document['openapi'],
                'components': components,
                'paths': {'/': {'post': probe}},
            },
        )
    return results


def nested_schema_issues(path):
    """Check child schemas independently even when their parent route or union fails."""
    doc = json.loads(path.read_text())
    components = doc.get('components', {})
    shape_maps = {'properties', 'patternProperties', 'dependentSchemas', '$defs', 'definitions'}
    shape_lists = {'oneOf', 'anyOf', 'allOf', 'prefixItems'}
    children = {
        'items',
        'contains',
        'additionalProperties',
        'additionalItems',
        'propertyNames',
        'not',
        'if',
        'then',
        'else',
        'unevaluatedProperties',
        'unevaluatedItems',
    }

    def pointer(base, key):
        return base + '/' + str(key).replace('~', '~0').replace('/', '~1')

    def schemas(schema, location):
        yield location, schema
        if isinstance(schema, dict):
            for k, v in schema.items():
                parent = pointer(location, k)
                if k in shape_maps and isinstance(v, dict):
                    for name, child in v.items():
                        yield from schemas(child, pointer(parent, name))
                elif k in shape_lists and isinstance(v, list):
                    for index, child in enumerate(v):
                        yield from schemas(child, pointer(parent, index))
                elif (
                    k in children
                    and isinstance(v, (dict, bool))
                    and not (k == 'additionalProperties' and isinstance(v, bool))
                ):
                    yield from schemas(v, parent)

    def walk(node, location):
        if isinstance(node, list):
            for index, v in enumerate(node):
                yield from walk(v, pointer(location, index))
        if isinstance(node, dict):
            for k, v in node.items():
                where = pointer(location, k)
                if location == '/components/schemas' or k == 'schema':
                    yield from schemas(v, where)
                elif k not in ('example', 'examples', 'default') and not k.startswith('x-'):
                    yield from walk(v, where)

    # Keep the original document and reference graph. A separate probe has no
    # route security or serialization policy: this audit measures only JSON codecs.
    probe = {'openapi': doc['openapi'], 'info': doc['info'], 'components': components, 'paths': {}}
    cache, failures = {}, {}
    count = 0
    for location, schema in walk(doc, ''):
        count += 1
        signature = json.dumps(schema, sort_keys=True, ensure_ascii=False, separators=(',', ':'))
        if signature not in cache:
            engine = routes.Contract.from_document(probe)
            engine.doc = doc
            try:
                engine.server.json_value(schema, 'AuditValue')
                engine.server.json_reader(schema, 'AuditValue')
                cache[signature] = None
            except (ValueError, KeyError, IndexError, TypeError, AttributeError) as error:
                cache[signature] = str(error)
        if cache[signature] is not None:
            failures[location] = cache[signature]
    return {'schema_locations': count, 'distinct_definitions': len(cache), 'issues': failures}


def sample(path):
    from openapi_fuzz import run_bend, test_directory, document, cases_for, REJECT

    doc = json.loads(path.read_text())
    schemas = doc['components']['schemas']
    if 'simple-user' in schemas:
        user = {k: 'https://example.org/user' for k in schemas['simple-user']['required']}
        user.update(id=2**53 + 1, site_admin=False, gravatar_id=None, email=None)
        samples = {
            'simple-user': (user, dict(user, id=2**63)),
            'rate-limit': ({'limit': 100, 'remaining': 99, 'reset': 1234, 'used': 1}, {}),
            'basic-error': ({'message': 'failed'}, {'message': True}),
        }
    elif 'invoice_setting_custom_field' in schemas:
        samples = {
            'address': ({'city': 'Lyon', 'country': None}, {'city': False}),
            'invoice_setting_custom_field': ({'name': 'abc', 'value': 'é'}, {'name': 'abc'}),
        }
    else:
        raise ValueError('No pinned Bend samples for this corpus')
    probe = document({k: schemas[k] for k in samples}, doc['openapi'])
    cases = []
    for i, (value, invalid) in enumerate(samples.values()):
        cases.extend(cases_for(i, value))
        cases.append((i, json.dumps({'payload': invalid}), REJECT))
    with test_directory() as tmp:
        run_bend(Path(tmp), probe, cases, path.name)
    print('PASS Bend', ', '.join(samples), len(cases), 'runtime cases', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('files', type=Path, nargs='+')
    parser.add_argument('--report', type=Path)
    parser.add_argument(
        '--schema-issues',
        type=Path,
        help='Audit nested JSON schemas independently and write failures by JSON Pointer',
    )
    parser.add_argument(
        '--verify-bend',
        action='store_true',
        help='Compile real component samples from the pinned GitHub and Stripe contracts',
    )
    args = parser.parse_args()
    report = {}
    for path in args.files:
        rows = inventory(path)
        report[path.name] = rows
        print(path.name, 'full document:', rows['document'], flush=True)
        for label, match in [
            ('schemas', lambda k: k.startswith('schema ')),
            ('operations', lambda k: k.split(' ')[0].lower() in routes.METHODS),
            ('wire only', lambda k: k.startswith('wire ')),
        ]:
            selected = [v for k, v in rows.items() if match(k)]
            print(label, selected.count('generated'), '/', len(selected), flush=True)
            print(
                Counter(
                    re.sub(r'^[A-Za-z_0-9.-]+: ', '', msg).split('[')[0]
                    for msg in selected
                    if msg != 'generated'
                ).most_common(5)
            )
    if args.report:
        args.report.write_text(json.dumps(report, indent=2, ensure_ascii=False) + '\n')

    if args.schema_issues:
        issues = {p.name: nested_schema_issues(p) for p in args.files}
        args.schema_issues.write_text(json.dumps(issues, indent=2, ensure_ascii=False) + '\n')
        for name, row in issues.items():
            print(
                name,
                row['schema_locations'],
                'schema locations,',
                len(row['issues']),
                'with a JSON codec diagnostic',
                flush=True,
            )

    if args.verify_bend:
        for path in args.files:
            sample(path)


if __name__ == '__main__':
    main()
