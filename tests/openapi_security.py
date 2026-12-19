"""OpenAPI cookie security, controller inference and generated route contracts."""
import json
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
BWF = ROOT / "scripts/bwf"
COOKIE = {"type": "apiKey", "in": "cookie", "name": "bwf_session"}
AUTH = {"Account": []}
SCHEMES = {"Account": COOKIE, "Other": {"type": "http", "scheme": "bearer"}}


def contract(operation, schemes=SCHEMES, **global_policy):
    op = {"operationId": "home", "responses": {"200": {"description": "OK",
          "content": {"text/html": {"schema": {"type": "string"}}}}}, **operation}
    return {"openapi": "3.1.0", "info": {"title": "Access", "version": "1"},
            "components": {"securitySchemes": schemes}, "paths": {"/": {"get": op}},
            **global_policy}


cases = [
    (contract({}), "Controller.Config"),
    (contract({}, security=[AUTH]), "Controller.SignedIn"),
    (contract({"security": []}, security=[AUTH]), "Controller.Config"),
    (contract({"security": [{}]}, security=[AUTH]), "Controller.Config"),
    (contract({"security": [{}, AUTH]}, security=[AUTH]), "Contract.Visitor"),
    (contract({}, security=[AUTH, {}]), "Contract.Visitor"),
    (contract({"security": [AUTH]}, {"Account": {"$ref": "#/components/securitySchemes/Base"}, "Base": COOKIE}), "Controller.SignedIn"),
    (contract({"x-bwf-access": "signed-in"}), None),
    (contract({"security": [AUTH]}, {}), None),
    (contract({"security": [AUTH]}, {"Account": dict(COOKIE, name="different")}), None),
    (contract({"security": [AUTH]}, {"Account": {**COOKIE, "in": "header"}}), None),
]
for invalid in [None, {}, [{"Other": []}], [{"Other": []}, {}], [AUTH, {"Other": []}],
                [{"Account": ["admin"]}], [{"Account": [], "Other": []}], [AUTH, {}, {}]]:
    cases.append((contract({"security": invalid}, security=[AUTH]), None))

worker = run([ROOT / "scripts/bend-tool", "OpenApi", "--worker", ROOT],
             input="".join(json.dumps(["compile", doc]) + "\n" for doc, _ in cases),
             check=True, stdout=-1, text=True)
for (doc, expected), line in zip(cases, worker.stdout.splitlines(), strict=True):
    status, result = json.loads(line)
    if expected:
        assert status == "ok" and f"case OnHome{{}}: {expected} ->" in result[0], (doc, result)
    else:
        assert status == "error" and ("security" in result or "x-bwf-access" in result), (doc, result)

with TemporaryDirectory() as tmp:
    app = Path(tmp)
    (app / ".bwf-project").write_bytes((ROOT / "templates/application/.bwf-project").read_bytes())
    (app / "main.bend").write_text('import Base\nimport ./Gen/Routes.bend as Routes\n\ndef main() -> String:\n  "ok"\n')
    doc = app / "openapi.json"
    route = app / "routes/get.bend"
    doc.write_text(json.dumps(contract({}, security=[AUTH])))
    run([BWF, "sync"], cwd=app, check=True)
    signed = route.read_text()
    assert "context: Controller.SignedIn" in signed

    def check(error=None):
        result = run([BWF, "check"], cwd=app, text=True, capture_output=True)
        log = result.stdout + result.stderr
        assert (result.returncode != 0) == bool(error) and (not error or error in log), log

    check()
    public = signed.replace("Controller.SignedIn", "Controller.Config")
    route.write_text(public)
    check("requires Controller.SignedIn")
    doc.write_text(json.dumps(contract({"security": []}, security=[AUTH])))
    check()
    route.write_text(signed)
    check("requires Controller.Config")
    session = public.replace("Controller.Config", "Web.Context").replace("as Controller", "as Web")
    # The fast dev path can reuse the dispatcher for a body edit, but a
    # context change with the same imports must trigger full generation.
    route.write_text(session)
    request = app / "refresh.json"
    for label, old, reuse in [
        ("body", session + "\n# previous version", True),
        ("context", session.replace("Web.Context", "Web.Config"), False),
    ]:
        output = app / f"{label}.bend"
        request.write_text(json.dumps({"root": str(ROOT), "path": str(route), "old": old,
                                       "output": str(output), "aliases": {}, "forms": {}}))
        run([ROOT / "scripts/bend-tool", "DevModule", request], check=True)
        assert output.exists() == reuse, label

    (app / "routes/layout.bend").write_text("""import Base
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html

def layout(context: Controller.Context, body: Html.Html) -> Html.Html:
  body
""")
    check()
    assert "case OnHome{}: Controller.Context ->" in (app / "Gen/Types.bend").read_text()
    route.write_text("# def action(context: Web.Context)\n" + public)
    check("cannot supply the session")
    doc.write_text(json.dumps(contract({"security": [AUTH, {}]})))
    (app / "routes/layout.bend").write_text("import Base\nimport bend-web-framework@0.1.2.0/Html.bend as Html\n\ndef layout(body: Html.Html) -> Html.Html:\n  body\n")
    check("requires Contract.Visitor")

with TemporaryDirectory() as tmp:
    app = Path(tmp)
    (app / ".bwf-project").write_bytes((ROOT / "templates/application/.bwf-project").read_bytes())
    (app / "main.bend").write_text('import Base\nimport ./Gen/Routes.bend as Routes\n\ndef main() -> String:\n  "ok"\n')
    (app / "openapi.yaml").write_bytes((ROOT / "tests/fixtures/visitor.openapi.yaml").read_bytes())
    run([BWF, "sync"], cwd=app, check=True)
    run([BWF, "check"], cwd=app, check=True)
    assert "Contract.Visitor" in (app / "routes/optional/delete.bend").read_text()

print("PASS OpenAPI session security, inheritance, sync, dev cache, signature changes and layouts")
