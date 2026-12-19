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
      x-bwf-response-formats: {'201': json, '202': html}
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
    check(SOURCE, DOCUMENT.replace("'201': json", "'201': html"), "incompatible response format")
    check(SOURCE, DOCUMENT.replace("'201': json", "'209': json"), "x-bwf-response-formats")
    print("PASS indexed HTTP status constructors and invalid format mappings")

    check(SOURCE, DOCUMENT.replace("operationId: publish", "operationId: publish\n      x-bwf-response-type: Publish"),
          "x-bwf-response-type was removed", "PublishResponse")
    shared = DOCUMENT.replace("responses:", "responses: &replies") + """
  /copy:
    post:
      operationId: copy
      x-bwf-response-formats: {'201': json, '202': html}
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
