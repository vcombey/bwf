"""Exercise OpenAPI URL templates through the same staged compiler as bwf build."""
from pathlib import Path
import json
from subprocess import run
import sys
import yaml
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from bsx import bend_source

EXAMPLE = ROOT / 'examples/openapi/Article.bsx'
SOURCE = EXAMPLE.read_text()
TEMPLATE = '/articles/{id}?{page}&{order}'


def compile_view(path, source, error=None):
    path.write_text(source)
    try:
        with bend_source(path, None, {}) as entry:
            result = run(['bend', str(entry)], text=True, capture_output=True)
    except ValueError as exc:
        if error and error in str(exc):
            return
        raise
    if error:
        assert result.returncode != 0 and error in result.stdout + result.stderr, result
        return
    assert result.returncode == 0, result.stdout + result.stderr
    return json.loads(result.stdout)


def main():
    with TemporaryDirectory(dir=EXAMPLE.parent) as folder:
        entry = Path(folder) / 'View.bsx'
        # This fixture sits one directory below the shipped example.
        source = SOURCE.replace('import ../../', 'import ../../../')
        valid = compile_view(entry, source)
        assert 'action="/articles/mon-article?page=2&amp;order=recent"' in valid
        assert 'href="/articles/mon-article"' in valid
        boosted = source.replace(', page:', ', +page:').replace(', order:', ', +order:')
        boosted = boosted.replace('action=', 'hx-post={url("' + TEMPLATE + '")} action=')
        boosted = boosted.replace('<a href=', '<a data-hx-get={url("/articles/{id}")} href=')
        rendered = compile_view(entry, boosted)
        assert 'hx-post="/articles/mon-article?page=2&amp;order=recent"' in rendered
        assert 'data-hx-get="/articles/mon-article"' in rendered
        compile_view(entry, boosted.replace('hx-post=', 'hx-delete='), 'Unknown OpenAPI route DELETE')
        compile_view(entry, boosted.replace('name="title"', 'name="typo"'), 'Unknown form field')
        rev = source.replace(TEMPLATE, '/articles/{id}?order={sort_order}&{page}').replace(', order:', ', sort_order:')
        assert compile_view(entry, rev) == valid
        none = source.replace('Some{Api.UpdateArticlePage{2, Unit{}}}', 'None{}')
        assert 'action="/articles/mon-article?order=recent"' in compile_view(entry, none)
        assert 'action="/articles/mon-article"' in compile_view(entry, none.replace('Some{Api.Recent{}}', 'None{}'))
        # HTML attribute order must not affect method selection.
        post = 'method="post" action={url("' + TEMPLATE + '")}'
        switched = 'action={url("' + TEMPLATE + '")} method="POST"'
        assert 'action="/articles/mon-article?page=2&amp;order=recent"' in compile_view(entry, source.replace(post, switched))
        for old, new, error in [
            ('?{page}&{order}', '?{oops}', 'Unknown query'),
            ('?{page}&{order}', '?{page}&page={other}', 'Duplicate query'),
            ('?{page}&{order}', '?{order', 'Expected {name}'),
            ('/articles/{id}?', '/article/{id}?', 'Unknown OpenAPI route'),
            ('method="post"', 'method="get"', 'named form controls'),
            ('name="title"', 'name="titel"', 'Unknown form field'),
            ('method="post"', 'method="post" enctype="multipart/form-data"', 'requires application/x-www-form-urlencoded'),
            ('?{page}&{order}', '?page={order}', 'UpdateArticlePage'),
            ('?{page}&{order}', '?order={missing}', 'missing'),
            ('UpdateArticlePage{2,', 'UpdateArticlePage{0,', 'Empty'),
            ('ArticleId{"mon-article",', 'ArticleId{"new",', 'Empty'),
        ]:
            compile_view(entry, source.replace(old, new), error)
        helper = 'def title_field() -> Html.Html:\n  <input name="titel" />\n\n'
        nested = source.replace('def editor(', helper + 'def editor(').replace('<input name="title" required />', '{title_field()}')
        compile_view(entry, nested, 'Unknown form field')
        contract = yaml.safe_load((ROOT / 'docs/examples/articles.openapi.yaml').read_text())
        content = contract['paths']['/articles/{id}']['post']['requestBody']['content']
        content['application/json'] = content.pop('application/x-www-form-urlencoded')
        (entry.parent / 'json-body.json').write_text(json.dumps(contract))
        compile_view(entry, source.replace('../../../docs/examples/articles.openapi.yaml', './json-body.json'), 'does not accept URL-encoded forms')
        content['application/x-www-form-urlencoded'] = content.pop('application/json')
        contract['paths']['/articles/{id}']['post']['parameters'][0]['required'] = True
        (entry.parent / 'required.json').write_text(json.dumps(contract))
        required = source.replace('../../../docs/examples/articles.openapi.yaml', './required.json')
        compile_view(entry, required.replace(TEMPLATE, '/articles/{id}?{order}'), 'Missing required query')
        contract['paths']['/articles/{id}']['post']['parameters'][0] = {
            'name': 'page', 'in': 'query', 'schema': {'type': 'string'},
        }
        (entry.parent / 'required.json').write_text(json.dumps(contract))
        free_text = required.replace('Api.UpdateArticlePage>', 'String>').replace('Api.UpdateArticlePage{2, Unit{}}', '"a & b/é"')
        assert 'page=a%20%26%20b%2F%C3%A9' in compile_view(entry, free_text)
        contract['paths']['/articles/fixed'] = {'get': {'operationId': 'fixed', 'responses': {'200': {'description': 'OK'}}}}
        (entry.parent / 'required.json').write_text(json.dumps(contract))
        compile_view(entry, free_text, 'Overlapping OpenAPI routes')
        wire = '''import Base
import ../../../libs/http/Http.bend as Http
import ../../../libs/http/Text.bend as Text
import ../../../src/Bwf/Route.bend as Route
import ../../../docs/examples/articles.openapi.yaml as Api

def decoded(path: Api.UpdateArticlePath, query: Api.UpdateArticleQuery, body: Api.UpdateArticleBody) -> String:
  Api.UpdateArticlePath{id} = path
  Api.UpdateArticleQuery{page, order} = query
  Api.UpdateArticleBody{title} = body
  Api.url_updateArticle(id, page, order) ++ " " ++ Api.encode_UpdateArticleBodyTitle(title)

def values(raw: String) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    +req : Http.Request <- Http.parse(raw)
    path : Api.UpdateArticlePath <- Route.match_path(Api.UpdateArticlePath, Api.route_updateArticle(), req)
    query : Api.UpdateArticleQuery <- Api.decode_UpdateArticleQuery(Http.request_query(req))
    fields : List<&2, Text.Field> <- Text.form(Http.request_body(req))
    body : Api.UpdateArticleBody <- Api.decode_UpdateArticleBody(fields)
    return decoded(path, query, body)

def report(result: Result<&2, &2, String, String>) -> String:
  match result:
    case Done{value}: value
    case Fail{message}: message

def main() -> String:
  report(values("POST /articles/mon-article?order=recent&page=2 HTTP/1.1\\r\\n\\r\\ntitle=A+B"))
'''
        assert compile_view(entry, wire) == '/articles/mon-article?page=2&order=recent A B'
        assert 'Duplicate scalar' in compile_view(entry, wire.replace('order=recent', 'order=recent&order=oldest'))
        assert 'Invalid UpdateArticlePage' in compile_view(entry, wire.replace('page=2', 'page=0'))
        assert 'Unknown form field' in compile_view(entry, wire.replace('title=A+B', 'titel=X'))
        contract['paths'].pop('/articles/fixed')
        contract['paths']['/articles/new'] = {'get': {'operationId': 'newArticle', 'responses': {'200': {'description': 'OK'}}}}
        (entry.parent / 'reserved.json').write_text(json.dumps(contract))
        precedence = '''import Base
import ../../../libs/http/Http.bend as Http
import ../../../src/Bwf/Controller.bend as Controller
import ../../../src/Bwf/Router.bend as Router
import ./reserved.json as Api

def first(found: List<&1, Router.Candidate>) -> String:
  match found:
    case Router.Candidate{_, pattern, _} <> _: pattern
    case Nil{}: ""

def endpoints() -> List<&1, Router.Endpoint>:
  [Router.handled_by(~Api.ShowArticlePath, ~Api.route_showArticle(), ~(cfg => args => IO.pure(Controller.Response, Controller.text(200, "show")))),
   Router.handled_by(~Unit, ~Api.route_newArticle(), ~(cfg => args => IO.pure(Controller.Response, Controller.text(200, "new"))))]

def chosen(request: Http.Request) -> String:
  first(Router.candidates(endpoints(), Controller.Config{"", "", False{}}, request, String.split("/articles/new", '/')))

def result(parsed: Result<&2, &2, String, Http.Request>) -> String:
  match parsed:
    case Done{request}: chosen(request)
    case Fail{message}: message

def main() -> String:
  result(Http.parse("GET /articles/new HTTP/1.1\\r\\n\\r\\n"))
'''
        assert compile_view(entry, precedence) == '/articles/new'
        crossed = {'openapi': '3.1.0', 'info': {'title': 'Crossing paths', 'version': '1'}, 'paths': {}}
        for path, key, name, kind in [
            ('/articles/{id}', 'id', 'showArticle', {'type': 'integer', 'format': 'uint32'}),
            ('/{section}/new', 'section', 'newArticle', {'type': 'string', 'enum': ['articles']}),
        ]:
            crossed['paths'][path] = {'get': {'operationId': name,
                'parameters': [{'in': 'path', 'name': key, 'required': True, 'schema': kind}],
                'responses': {'200': {'description': 'OK'}}}}
        (entry.parent/'reserved.json').write_text(json.dumps(crossed))
        chosen = precedence.replace('~Unit, ~Api.route_newArticle()', '~Api.NewArticlePath, ~Api.route_newArticle()')
        assert compile_view(entry, chosen) == '/:section/new'
    print('PASS OpenAPI BSX URL rendering, schema diagnostics and request round trip')


if __name__ == '__main__':
    main()
