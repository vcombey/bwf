"""Check generated handler signatures, replies and JSON bodies using the Bend compiler."""

import json
from pathlib import Path
from tempfile import TemporaryDirectory

from openapi_urls import EXAMPLE, compile_view

SOURCE = '''import Base
import ./service.json as Api
import ../../../src/Bwf/Controller.bend as Controller
import ../../../src/Bwf/Contract.bend as Contract
import ../../../libs/http/Http.bend as Http
import ../../../libs/json/Json.bend as Json

def view(config: Controller.Config) -> IO(Api.ViewResponse):
  IO.pure(Api.ViewResponse, Api.View200{"ready"})

def store(config: Controller.Config, record: Api.Message) -> IO(Api.StoreResponse):
  IO.pure(Api.StoreResponse, Api.Store201{record})

def dispatch(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnView{}: view
    case Api.OnStore{}: store

def read(raw: Result<&2, &2, String, Http.Request>) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    request : Http.Request <- raw
    typed : Api.Message <- Contract.read_body(~Api.Message, ~Api.read_json_Message, request)
    Json.render(Api.json_Message(typed))

def main() -> String:
  Result.default(&2, &2, String, String, read(Http.parse("POST /messages HTTP/1.1\\r\\nContent-Type: application/json; charset=utf-8\\r\\n\\r\\nPAYLOAD")), "rejected")
'''


def main():
    payload = {'text': 'a & b', 'labels': ['x', 'y'], 'urgent': True}
    schema = {'$ref': '#/components/schemas/Message'}
    message = {
        'type': 'object',
        'additionalProperties': False,
        'required': ['text', 'labels'],
        'properties': {
            'text': {'type': 'string'},
            'labels': {'type': 'array', 'items': {'type': 'string'}},
            'urgent': {'type': 'boolean'},
        },
    }
    media = {'application/json': {'schema': schema}}
    get = {
        'operationId': 'view',
        'responses': {'200': {'description': 'OK', 'content': {'text/plain': {'schema': {'type': 'string'}}}}},
    }
    post = {
        'operationId': 'store',
        'requestBody': {'required': True, 'content': media},
        'responses': {'201': {'description': 'Created', 'content': media}},
    }
    post['responses']['303'] = {
        'description': 'See other',
        'headers': {'Location': {'required': True, 'schema': {'type': 'string', 'format': 'uri-reference'}}},
    }
    doc = {
        'openapi': '3.1.0',
        'info': {'title': 'Messages', 'version': '1'},
        'paths': {'/': {'get': get}, '/messages': {'post': post}},
        'components': {'schemas': {'Message': message}},
    }
    with TemporaryDirectory(dir=EXAMPLE.parent) as tmp:
        directory = Path(tmp)
        (directory / 'service.json').write_text(json.dumps(doc))
        entry = directory / 'Test.bend'

        def with_body(value):
            return SOURCE.replace('PAYLOAD', json.dumps(json.dumps(value))[1:-1])

        source = with_body(payload)
        assert json.loads(compile_view(entry, source)) == payload
        assert json.loads(compile_view(entry, with_body({'text': '', 'labels': []}))) == {
            'text': '',
            'labels': [],
        }
        for value in ({'text': 'missing labels'}, {**payload, 'urgent': 'yes'}, {**payload, 'extra': 1}):
            assert compile_view(entry, with_body(value)) == 'rejected'
        assert compile_view(entry, source.replace('application/json;', 'text/plain;')) == 'rejected'
        compile_view(entry, source.replace('case Api.OnStore{}: store', 'case Api.OnStore{}: view'), 'expected')
        compile_view(entry, source.replace('    case Api.OnStore{}: store\n', ''), 'OnStore')
        compile_view(entry, source.replace('Api.Store201{record}', 'Api.Store201{"invalid"}'), 'Message')
        compile_view(
            entry,
            source.replace('Api.Store201{record}', 'Api.Store303{Contract.To{Api.url_store()}}'),
            'Destination',
        )
        assert (
            json.loads(
                compile_view(
                    entry, source.replace('Api.Store201{record}', 'Api.Store303{Contract.To{Api.ToView{}}}')
                )
            )
            == payload
        )
        compile_view(entry, source.replace('Api.Store201{record}', 'Api.View200{"invalid"}'), 'StoreResponse')
    print('PASS OpenAPI exhaustive dispatch, typed replies, JSON request and response codecs')


if __name__ == '__main__':
    main()
