"""Exercise the generated dispatcher of a fresh app through public HTTP responses."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
import os

ROOT = Path(__file__).resolve().parents[1]
BWF = ROOT / "scripts/bwf"
IMPORTS = """import Base
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Text.bend as Text
"""

with TemporaryDirectory() as tmp:
    app = Path(tmp) / "section"
    env = dict(os.environ, TMPDIR=tmp, BEND_LIB=os.environ.get("BEND_LIB", str(Path.home() / ".bend/lib")))
    run([BWF, "new", app], check=True)
    routes = app / "routes"
    assert "<title>section</title>" in (routes / "layout.bend").read_text()
    (routes / "layout.bend").write_text(IMPORTS + """
def layout(body: Html.Html) -> Html.Html:
  <html><head><title>App</title></head><body><nav>Shared navigation</nav>{body}</body></html>
""")
    (routes / "not_found.bend").write_text(IMPORTS + """
def not_found() -> Html.Html:
  <p>Global missing</p>
""")
    (routes / "error.bend").write_text(IMPORTS + """
def error() -> Html.Html:
  <p>Parent failure</p>
""")
    with (app / "openapi.yaml").open("a") as f:
        f.write("""
  /mixed:
    get:
      operationId: mixed
      responses:
        '404':
          description: Missing
          content:
            text/html:
              schema: {type: string}
            application/json:
              schema: {type: string}
  /admin/{name}:
    parameters:
      - name: name
        in: path
        required: true
        schema: {type: string}
    get:
      operationId: member
      x-bwf-access: public
      responses:
        '200':
          description: Member
          content:
            text/html:
              schema: {type: string}
        '404':
          description: Missing member
          content:
            text/html:
              schema: {type: string}
""")
    (routes / "mixed").mkdir()
    (routes / "mixed/get.bend").write_text(IMPORTS + """
import ../../Gen/Api.bend as Api
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Accept.bend as Accept

def action(config: Controller.Config, format: Accept.Representation) -> IO(Api.MixedResponse<format>):
  match format:
    case Accept.Html{}: do IO<Api.MixedResponse<Accept.Html{}>>: return Api.Mixed404Page{Unit{}}
    case Accept.Json{}: do IO<Api.MixedResponse<Accept.Json{}>>: return Api.Mixed404Page{"missing"}
""")
    admin = routes / "admin"
    member = admin / "_name"
    member.mkdir(parents=True)
    (admin / "layout.bend").write_text(IMPORTS + """
def layout(body: Html.Html) -> IO(Html.Html):
  do IO<Html.Html>:
    return <aside><h2>Admin</h2>{body}</aside>
""")
    (member / "layout.bend").write_text(IMPORTS + """
import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/ErrorPage.bend as ErrorPage

import ../../../Gen/Api.bend as Api

def render(name: String, body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  match name:
    case "fail": Action.Task{do IO<Result<&1, &1, ErrorPage.Error, Html.Html>>: return Fail{ErrorPage.Internal{}}}
    case other: do Action.Task<ErrorPage.Error, Html.Html>: return <main><small>{other}</small>{body}</main>

def layout(name: Api.MemberNameSegment, body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  render(Api.encode_MemberNameSegment(name), body)
""")
    (member / "not_found.bend").write_text(IMPORTS + """
import ../../../Gen/Api.bend as Api

def not_found(name: Api.MemberNameSegment) -> Html.Html:
  <p>Missing {Api.encode_MemberNameSegment(name)}</p>
""")
    (member / "get.bend").write_text(IMPORTS + """
import ../../../Gen/Api.bend as Api
import bend-web-framework@0.1.1.0/Controller.bend as Controller

def respond(name: String) -> IO(Api.MemberResponse):
  match name:
    case "gone": do IO<Api.MemberResponse>: return Api.Member404Page{}
    case "login": do IO<Api.MemberResponse>: return Api.Member200{<html><body>Login only</body></html>}
    case _: do IO<Api.MemberResponse>: return Api.Member200{<><head><title>Member</title></head><p>Page</p></>}

def action(config: Controller.Config, name: Api.MemberNameSegment) -> IO(Api.MemberResponse):
  respond(Api.encode_MemberNameSegment(name))
""")
    (app / "probe.bend").write_text("""import Base
import ./main.bend as App
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Http.bend as Http
import bend-web-framework@0.1.1.0/Text.bend as Text

def show(response: Http.Response) -> IO(Unit):
  Http.Response{status, _, html} = response
  IO.print(U32.show(status) ++ " " ++ html)

def get(path: String, accept: String) -> IO(Unit):
  do IO<Unit>:
    response : Http.Response <- App.app(Controller.Config{"", "/", False{}}, Http.Request{"GET", path, [], [Text.Field{"Accept", accept}], ""})
    show(response)

def main() -> IO(Unit):
  do IO<Unit>:
    get("/", "text/html")
    get("/admin/A%20B", "text/html")
    get("/admin/gone", "text/html")
    get("/admin/login", "text/html")
    get("/admin/fail", "text/html")
    get("/admin/unknown/extra", "text/html")
    get("/administrator", "text/html")
    get("/admin/unknown/extra", "application/json")
    get("/mixed", "text/html")
    get("/mixed", "application/json")
""")
    run([BWF, "sync"], cwd=app, env=env, check=True)
    result = run([BWF, "test", "--entry", "probe.bend", "--target", os.getenv("BWF_TEST_TARGET", "js"),
                  "--output", "build/probe.js"], cwd=app, env=env, text=True, stdout=-1, check=True)
    lines = [line for line in result.stdout.splitlines() if line.startswith(("200 ", "404 ", "500 "))]
    home, page, gone, login, fail, missing, global404, json, mixed, api = lines
    assert "Global missing" in mixed and mixed.startswith("404 ") and api == '404 "missing"'
    assert home.startswith("200 <!doctype html>") and "Shared navigation" in home
    assert page.count("<title>") == 1 and "<title>Member</title>" in page
    assert page.index("Shared navigation") < page.index("Admin") < page.index("A B") < page.index("Page")
    assert 'data-bwf-layout="' in page and 'data-bwf-page' in page
    assert gone.startswith("404 ") and "Missing gone" in gone and "Admin" in gone
    assert "Login only" in login and "Shared navigation" not in login and "Admin" not in login
    assert fail.startswith("500 ") and "Parent failure" in fail and "Admin" not in fail
    assert missing.startswith("404 ") and "Missing unknown" in missing and "Admin" in missing
    assert "Global missing" in global404 and "Admin" not in global404
    assert json.startswith('404 {"statusCode":404') and "<html" not in json
    (routes / "layout.bend").write_text(IMPORTS + """
import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/ErrorPage.bend as ErrorPage

def layout(body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  Action.Task{do IO<Result<&1, &1, ErrorPage.Error, Html.Html>>: return Fail{ErrorPage.Internal{}}}
""")
    broken = run(result.args, cwd=app, env=env, text=True, stdout=-1, check=True)
    assert "Parent failure" in next(line for line in broken.stdout.splitlines() if line.startswith("500 "))
    (admin / "layout.bend").write_text(IMPORTS + """
import bend-web-framework@0.1.1.0/Controller.bend as Controller

def layout(context: Controller.SignedIn, body: Html.Html) -> Html.Html:
  body
""")
    denied = run([BWF, "check"], cwd=app, env=env, capture_output=True, text=True)
    assert denied.returncode and "routes/admin/layout.bend" in denied.stderr + denied.stdout
    print("PASS generated layouts, typed parameters, local errors, access and negotiation")
