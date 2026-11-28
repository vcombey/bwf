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
            contract.doc = {k: v for k, v in doc.items() if k != 'components'}
            contract.source({})
            results[label] = 'generated'
        except ValueError as error:
            results[label] = str(error)
    assess('document', document)
    for path_key, item in document.get('paths', {}).items():
        common = {k:v for k,v in item.items() if k not in routes.METHODS}
        for method in routes.METHODS.intersection(item):
            assess(f'{method.upper()} {path_key}', dict(base, paths={path_key: {**common, method:item[method]}}))
    for name in components.get('schemas', {}):
        ref = {'$ref': '#/components/schemas/' + name.replace('~','~0').replace('/','~1')}
        media = {'application/json': {'schema': ref}}
        probe = {'operationId': 'probe', 'requestBody': {'required':True, 'content':media}, 'responses':{'200':{'description':'OK','content':media}}}
        assess('schema '+name, {'info':document['info'], 'openapi':document['openapi'], 'components':components, 'paths':{'/':{'post':probe}}})
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('files', type=Path, nargs='+')
    parser.add_argument('--report', type=Path)
    args = parser.parse_args()
    report = {}
    for path in args.files:
        rows = inventory(path)
        report[path.name] = rows
        print(path.name, 'full document:', rows['document'], flush=True)
        for schema in (False, True):
            selected = [v for k,v in rows.items() if k != 'document' and k.startswith('schema ') == schema]
            print('schemas' if schema else 'operations', selected.count('generated'), '/', len(selected), flush=True)
            print(Counter(re.sub(r'^[A-Za-z_0-9.-]+: ', '', msg).split('[')[0] for msg in selected if msg!='generated').most_common(5))
    if args.report:
        args.report.write_text(json.dumps(report, indent=2, ensure_ascii=False)+'\n')


if __name__ == '__main__':
    main()
