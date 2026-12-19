"""Exercise the generated dispatcher of a fresh app through public HTTP responses."""
from pathlib import Path
from tempfile import TemporaryDirectory
from subprocess import run
import os
import re

ROOT = Path(__file__).resolve().parents[1]
BWF = ROOT / "scripts/bwf"
IMPORTS = """import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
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
  /failure:
    get:
      operationId: failure
      responses:
        '200':
          description: Read a value
          content:
            text/html:
              schema: {type: string}
        '500':
          description: Query failed
          x-bwf-error-page: true
          content:
            text/plain:
              schema: {type: string}
            text/html:
              schema: {type: string}
            application/json:
              schema:
                type: object
                required: [statusCode, message]
                properties:
                  statusCode: {type: integer}
                  message: {type: string}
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
  /admin/{name}/more:
    parameters: &memberParameters
      - name: name
        in: path
        required: true
        schema: {$ref: '#/components/schemas/MemberName'}
    get:
      operationId: more
      responses:
        '200':
          description: Member details
          content:
            text/html:
              schema: {type: string}
  /admin/{name}:
    parameters: *memberParameters
    get:
      operationId: member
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
    # Two independent OpenAPI operations can share a folder and use
    # different codecs. Its menu requires neither parameter.
    with (app / "openapi.yaml").open("a") as f:
        for suffix, kind in (("stats", "integer"), ("members", "string")):
            f.write(f"""
  /teams/{{id}}/{suffix}:
    get:
      operationId: {suffix}
      parameters:
        - name: id
          in: path
          required: true
          schema: {{type: {kind}}}
      responses:
        '200':
          description: Page
          content:
            text/html:
              schema: {{type: string}}
""")
    with (app / "openapi.yaml").open("a") as f:
        f.write("""
components:
  schemas:
    MemberName:
      type: string
      minLength: 1
      not:
        type: string
        enum: [., ..]
""")
    teams = routes / "teams/_id"
    teams.mkdir(parents=True)
    (teams / "layout.bend").write_text(IMPORTS + """
def layout(body: Html.Html) -> Html.Html:
  <aside>Team menu{body}</aside>
""")
    (teams / "not_found.bend").write_text(IMPORTS + """
def not_found() -> Html.Html:
  <p>Team missing</p>
""")
    failure = routes / "failure"
    failure.mkdir()
    (failure / "get.bend").write_text(IMPORTS + '''
import ../../Gen/Types.bend as Api
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def action(
  config: Controller.Config
) -> Action.Task<Api.FailureResponse>:
  db : String = "host=127.0.0.1 port=1 dbname=postgres connect_timeout=1"
  do Action.Task:
    title <- sql(db) """SELECT 'do Action.Task:'::text"""
    return Api.Failure200{<p>{title}</p>} # unreachable
''')
    (routes / "mixed").mkdir()
    (routes / "mixed/get.bend").write_text(IMPORTS + """
import ../../Gen/Types.bend as Api
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Accept.bend as Accept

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
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/ErrorPage.bend as ErrorPage

import ../../../Gen/Types.bend as Api

def render(name: String, body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  match name:
    case "fail": Action.Task{do IO<Result<&1, &1, ErrorPage.Error, Html.Html>>: return Fail{ErrorPage.Internal{}}}
    case other: do Action.Task<ErrorPage.Error, Html.Html>: return <main><small>{other}</small>{body}</main>

def layout(name: Api.MemberName, body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  render(Api.encode_MemberName(name), body)
""")
    (member / "not_found.bend").write_text(IMPORTS + """
import ../../../Gen/Types.bend as Api

def not_found(name: Api.MemberName) -> Html.Html:
  <p>Missing {Api.encode_MemberName(name)}</p>
""")
    (member / "get.bend").write_text(IMPORTS + """
import ../../../Gen/Types.bend as Api
import bend-web-framework@0.1.2.0/Controller.bend as Controller

import bend-web-framework@0.1.2.0/Action.bend as Action

def respond(name: String) -> Api.MemberResponse:
  match name:
    case "gone": Api.Member404Page{}
    case "login": Api.Member200{<html><body>Login only</body></html>}
    case _: Api.Member200{<><head><title>Member</title></head><p>Page</p></>}

def action(config: Controller.Config, name: Api.MemberName) -> Action.Task<Api.MemberResponse>:
  do Action.Task:
    return respond(Api.encode_MemberName(name))
""")
    (app / "probe.bend").write_text("""import Base
import ./main.bend as App
import ./Gen/Routes.bend as GenRoutes
import bend-web-framework@0.1.2.0/Router.bend as Router
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Text.bend as Text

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
    legacy : Http.Response <- Router.dispatch(~(body => body), GenRoutes.endpoints(), Controller.Config{"", "/", False{}},
      Http.Request{"GET", "/admin/gone", [], [Text.Field{"Accept", "application/json"}], ""})
    show(legacy)
    get("/teams/acme/members/unknown", "text/html")
    get("/failure", "text/html")
    get("/failure", "application/json")
    get("/failure", "text/plain")
    partial : Http.Response <- App.app(Controller.Config{"", "/", False{}},
      Http.Request{"GET", "/admin/A%20B", [], [Text.Field{"hx-request", "true"}, Text.Field{"hx-target", "member"}], ""})
    show(partial)
""")
    run([BWF, "sync"], cwd=app, env=env, check=True)
    target = os.getenv("BWF_TEST_TARGET", "js")

    def probe():
        if target == "native":
            binary = app / "build/probe"
            run([BWF, "build", "--entry", "probe.bend", "--target", target, "--output", binary],
                cwd=app, env=env, check=True)
            command = [binary]
        else:
            command = [BWF, "test", "--entry", "probe.bend", "--target", target]
        return run(command, cwd=app, env=env, text=True, stdout=-1, check=True)

    result = probe()
    types = (app / "Gen/Types.bend").read_text()
    assert "Member200{" in types and not re.search(r"\bMember[0-9]{3}Fragment\b", types)
    lines = [line for line in result.stdout.splitlines() if line.startswith(("200 ", "404 ", "500 "))]
    home, page, gone, login, fail, missing, global404, json, mixed, api, legacy, team, html500, json500, plain500, partial = lines
    assert partial.startswith("200 ") and "Page" in partial, partial
    assert all(marker not in partial for marker in ("<title>", "Shared navigation", "Admin", "data-bwf-layout")), partial
    assert html500.startswith("500 ") and "Parent failure" in html500 and "Shared navigation" in html500, html500
    assert json500 == '500 {"statusCode":500,"message":"Request failed"}', json500
    assert plain500 == "500 Request failed", plain500
    assert "Team menu" in team and "Team missing" in team and team.startswith("404 "), team
    assert legacy.startswith("404 <!doctype html>") and "Page not found" in legacy, legacy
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
    # A database outage while rendering the root must not recurse through
    # the same layout. Exercise real TypedSQL, without a running app pool.
    (routes / "layout.bend").write_text(IMPORTS + '''
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/ErrorPage.bend as ErrorPage
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def layout(body: Html.Html) -> Action.Task<ErrorPage.Error, Html.Html>:
  db : String = "host=127.0.0.1 port=1 dbname=postgres connect_timeout=1"
  do Action.Task<ErrorPage.Error, Html.Html>:
    title <- sql(db) """SELECT 'Navigation'::text"""
    return <nav>{title}{body}</nav>
''')
    broken = probe()
    assert "Parent failure" in next(line for line in broken.stdout.splitlines() if line.startswith("500 "))
    controller = member / "get.bend"
    valid = controller.read_text()
    controller.write_text(valid.replace("return respond(Api.encode_MemberName(name))", 'return redirect(url("/unknown"))'))
    bad_url = run([BWF, "check"], cwd=app, env=env, capture_output=True, text=True)
    assert bad_url.returncode and "Unknown OpenAPI route GET /unknown" in bad_url.stderr + bad_url.stdout
    controller.write_text(valid)
    spec = app / "openapi.yaml"
    original = spec.read_text()
    spec.write_text(original.replace("statusCode: {type: integer}", "statusCode: {type: string}"))
    invalid = run([BWF, "check"], cwd=app, env=env, capture_output=True, text=True)
    assert invalid.returncode and "x-bwf-error-page" in invalid.stderr + invalid.stdout
    spec.write_text(original)
    (admin / "layout.bend").write_text(IMPORTS + """
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def layout(context: Controller.SignedIn, body: Html.Html) -> Html.Html:
  body
""")
    denied = run([BWF, "check"], cwd=app, env=env, capture_output=True, text=True)
    assert denied.returncode and "routes/admin/layout.bend" in denied.stderr + denied.stdout
    print("PASS generated layouts, typed parameters, local errors, access and negotiation")
