"""Response constructors belong to one operation and its declared representations."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
DOCUMENT = """openapi: 3.1.0
info: {title: Formats, version: '1'}
paths:
  /publish:
    post:
      operationId: publish
      responses:
        '201':
          description: Published
          content:
            application/json: {schema: {type: string}}
        '202':
          description: Preview
          content:
            text/html: {schema: {type: string}}
        '406': {description: Unacceptable}
"""
SOURCE = '''import Base
import ./service.yaml as Api
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Accept.bend as Accept

def created() -> Api.PublishResponse<Accept.Json{}>:
  Api.Publish201{"ok", Unit{}}

def preview() -> Api.PublishResponse<Accept.Html{}>:
  Api.Publish202{Html.Fragment{[]}, Unit{}}
'''
with TemporaryDirectory() as tmp:
    app = Path(tmp)
    (app/".bwf-project").write_bytes((ROOT/"templates/application/.bwf-project").read_bytes())

    def check(source, doc=DOCUMENT, *errors):
        (app/"service.yaml").write_text(doc)
        (app/"main.bend").write_text(source)
        result = run([ROOT/"scripts/bwf","check"],cwd=app,capture_output=True,text=True)
        log = result.stdout+result.stderr
        assert (result.returncode != 0) == bool(errors) and all(t in log for t in errors), log

    check(SOURCE)
    check(SOURCE.replace("Accept.Json{}", "Accept.Html{}"), DOCUMENT, "Empty", "Unit", "created")
    check(SOURCE.replace("Accept.Html{}", "Accept.Json{}"), DOCUMENT, "Empty", "Unit", "preview")
    print("PASS inferred JSON and HTML success constructors")

    # Compile the redirect pairs next to operations that must stay unrestricted.
    redirects = """openapi: 3.1.0
info: {title: Redirects, version: '1'}
paths:
  /:
    get:
      operationId: home
      responses:
        '200': {description: OK}
    post:
      operationId: publish
      responses:
        '201':
          description: Published
          content:
            application/vnd.journal+json: {schema: {type: string}}
        '303': {$ref: '#/components/responses/Redirect'}
        '406': {description: Unacceptable}
    delete:
      operationId: remove
      responses:
        '204': {description: Deleted}
        '303': {$ref: '#/components/responses/Redirect'}
        '406': {description: Unacceptable}
  /other:
    delete:
      operationId: clear
      responses:
        '204': {description: Cleared}
        '303': {description: No Location header}
        '404': {description: Missing, content: {text/html: {schema: {type: string}}}}
components:
  responses:
    Redirect:
      description: See other
      headers:
        location: {required: true, schema: {type: string}}
"""
    paired = SOURCE.split("def preview")[0] + """def deleted() -> Api.RemoveResponse<Accept.Json{}>:
  Api.Remove204{Unit{}}

def redirected(target: Contract.Redirect<Api.Destination>) -> Api.RemoveResponse<Accept.Html{}>:
  Api.Remove303{target, Unit{}}

def cleared() -> Api.ClearResponse:
  Api.Clear204{}
"""
    check(paired, redirects)
    check(paired.replace("RemoveResponse<Accept.Json{}>", "RemoveResponse<Accept.Html{}>"),
          redirects, "Empty", "Unit", "deleted")
    check(paired.replace("RemoveResponse<Accept.Html{}>", "RemoveResponse<Accept.Json{}>"),
          redirects, "Empty", "Unit", "redirected")
    print("PASS redirects with JSON or 204, unpaired successes and unrelated errors")

    check(SOURCE, DOCUMENT.replace("operationId: publish", "operationId: publish\n      x-bwf-response-type: Publish"),
          "x-bwf-response-type was removed", "PublishResponse")
    shared = DOCUMENT.replace("responses:", "responses: &replies") + """
  /copy:
    post:
      operationId: copy
      responses: *replies
"""
    both = SOURCE + """
def copied() -> Api.CopyResponse<Accept.Json{}>:
  Api.Copy201{"ok", Unit{}}
"""
    check(both, shared)
    check(both.replace("Api.Copy201", "Api.Publish201"), shared, "copied", "CopyResponse", "PublishResponse")
    check(SOURCE, shared.replace("operationId: copy", "operationId: Publish"),
          "duplicate generated response type PublishResponse")
    print("PASS identical OpenAPI responses produce distinct operation types")

    # Neither schema belongs to an operation. The example is data, not a dependency.
    independent = DOCUMENT + """
components:
  schemas:
    ArticleCard:
      type: object
      properties:
        author: {$ref: '#/components/schemas/Author'}
      required: [author]
      additionalProperties: false
    Author:
      type: object
      properties:
        name: {type: string}
      required: [name]
      additionalProperties: false
    'Label/~%':
      type: string
      minLength: 1
  examples:
    sample:
      value: {$ref: '#/components/schemas/ArticleCard'}
"""
    model = SOURCE + """
def roundtrip(row: Api.ArticleCard) -> Result<&2, &2, String, Api.ArticleCard>:
  Api.read_json_ArticleCard(Api.json_ArticleCard(row))

def author(row: Api.Author) -> Result<&2, &2, String, Api.Author>:
  Api.read_json_Author(Api.json_Author(row))
"""
    check(model, independent)
    check(SOURCE, independent.replace("schemas/Author", "schemas/Missing"), "Unresolved JSON pointer")
    check(SOURCE, independent.replace("schemas/Author", "schemas/ArticleCard"), "Recursive JSON")
    print("PASS standalone models, nested codecs and invalid references")
