# A generated router publishes only the typed selection.
import json
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
BWF = ROOT / "scripts/bwf"
PROBE = r'''import Base
import ./Gen/Routes.bend as Routes
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Text.bend as Text

def show(response: Http.Response) -> IO(Unit):
  Http.Response{status, _, body} = response
  IO.print(U32.show(status) ++ " " ++ body)

def request(call: String) -> IO(Unit):
  do IO<Unit>:
    response : Http.Response <- Routes.dispatch(Controller.Config{"", "/", False{}},
      Http.Request{"POST", "/mcp", [], [Text.Field{"content-type", "application/json"}], "{\"jsonrpc\":\"2.0\",\"id\":1," ++ call ++ "}"})
    show(response)

def main() -> IO(Unit):
  do IO<Unit>:
    request("\"method\":\"tools/list\",\"params\":{}")
    request("\"method\":\"tools/call\",\"params\":{\"name\":\"hidden\"}")
'''
TOOLS = '''import Base
import ./Gen/Types.bend as Gen

def tools() -> List<&2, Gen.McpTool>:
  [Gen.McpVisible{}]
'''


def read_operation(name):
    return {"get": {"operationId": name, "responses": {"200": {
        "description": "OK", "content": {"application/json": {"schema": {"type": "string"}}}}}}}


with TemporaryDirectory() as tmp:
    app = Path(tmp)
    (app / ".bwf-project").write_bytes((ROOT / "templates/application/.bwf-project").read_bytes())
    (app / "main.bend").write_text(PROBE)
    doc = {"openapi": "3.1.0", "info": {"title": "Tools", "version": "1"},
           "paths": {"/visible": read_operation("visible"), "/hidden": read_operation("hidden")}}
    spec = app / "openapi.json"
    spec.write_text(json.dumps(doc))
    tools = app / "mcp.bend"
    run([BWF, "sync"], cwd=app, check=True)

    def probe():
        result = run([BWF, "test", "--entry", "main.bend", "--target", "js"], cwd=app, check=True, text=True, stdout=-1)
        return [line for line in result.stdout.splitlines() if line[:3].isdigit()]

    tools.write_text(TOOLS)
    catalog, denied = probe()
    assert catalog.startswith("200 "), catalog
    assert [t["name"] for t in json.loads(catalog[4:])["result"]["tools"]] == ["visible"], catalog
    assert "Unknown tool" in denied, denied

    # An HTTP operation that stops returning JSON must also lose its constructor.
    doc["paths"]["/visible"]["get"]["responses"]["200"]["content"] = {"text/plain": {"schema": {"type": "string"}}}
    spec.write_text(json.dumps(doc))
    invalid = run([BWF, "check"], cwd=app, text=True, capture_output=True)
    assert invalid.returncode and "McpVisible" in invalid.stderr + invalid.stdout, invalid
    tools.unlink()
    catalog, denied = probe()
    assert catalog.startswith("404 ") and denied.startswith("404 "), (catalog, denied)
    print("PASS typed MCP selection, direct call rejection, incompatible tool and removal of /mcp")
