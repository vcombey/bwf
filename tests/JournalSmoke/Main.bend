import Base
import ./Client.bend as C
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/JsonEqual.bend as Equal
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def free_port() -> IO(Result<&1, &1, U32 & String, U32>):
  import "./port.c"

def occurrences(page: String, key: String) -> Nat:
  List.length(&2, String, C.values(page, key))

def layout(+page: String, title: String) -> IO(Unit):
  Probe.expect(String.starts_with(page, "<!doctype html><html lang=\"en\">") &&
    Nat.is_eq(occurrences(page, "<!doctype html>"), 1n) && Nat.is_eq(occurrences(page, "<main>"), 1n) &&
    Nat.is_eq(occurrences(page, "<nav aria-label=\"Main navigation\" class=\"flex items-center gap-6\">"), 1n) &&
    String.contains(page, "<title>" ++ title ++ "</title>") && String.contains(page, "<link rel=\"stylesheet\" href=\"/static/app.css\">"), "Incorrect Journal layout")

def no_cookie(r: C.Reply) -> IO(Unit):
  Probe.expect(String.is_empty(C.header(r, "set-cookie")), "Unexpected session cookie")

def bad_queries(xs: List<&2, String>, +guest: C.Client) -> IO(Unit):
  match xs:
    case Nil{}: IO.pure(Unit, Unit{})
    case q <> rest:
      do IO<Unit>:
        r : C.Reply <- C.get(guest, "/?" ++ q, "400")
        no_cookie(r)
        bad_queries(rest, guest)

def allowed(header: String) -> Bool:
  +names = String.split(header, ',')
  +trimmed = Doc.map2(~String, ~String, ~String.trim, names)
  Nat.is_eq(List.length(&2, String, trimmed), 3n) && List.contains(~String, ~String.eq, trimmed, "GET") &&
    List.contains(~String, ~String.eq, trimmed, "HEAD") && List.contains(~String, ~String.eq, trimmed, "POST")

def offline(+guest: C.Client, contract: String) -> IO(Unit):
  do IO<Unit>:
    +health : C.Reply <- C.get(guest, "/healthz", "200")
    no_cookie(health)
    Probe.expect(String.eq(C.body(health), "ok"), "Unexpected health response")
    +head : C.Reply <- C.request(guest, "HEAD", "/healthz", [], "200")
    Probe.expect(String.is_empty(C.body(head)) && String.eq(C.header(head, "content-length"), "2"), "Invalid HEAD response")
    +spec : C.Reply <- C.get(guest, "/docs/openapi.json", "200")
    no_cookie(spec)
    actual : Json.Json <- Probe.parse(Json.parse(C.body(spec)))
    source : String <- Host.read(contract)
    expected : Json.Json <- Probe.parse(Json.parse(source))
    Probe.expect(Equal.equal(actual, expected), "Published OpenAPI contract differs from source")
    bad_queries(["page=wrong", "page=4294967296", "page=0&page=1", "feed=typo"], guest)
    +css : C.Reply <- C.get(guest, "/static/app.css", "200")
    no_cookie(css)
    +styles : String = C.body(css)
    Probe.expect(String.eq(C.header(css, "content-type"), "text/css; charset=utf-8") && String.contains(styles, ".flex{display:flex}") &&
      String.contains(styles, ".gap-6{") && String.contains(styles, ".whitespace-pre-wrap{white-space:pre-wrap}") &&
      Bool.not(String.contains(styles, "@import \"tailwindcss")), "Unexpected Tailwind stylesheet")
    _ : C.Reply <- C.get(guest, "/does-not-exist", "404")
    method : C.Reply <- C.request(guest, "PUT", "/login", [], "405")
    Probe.expect(allowed(C.header(method, "allow")), "Invalid Allow header")
    +redirect : C.Reply <- C.get(guest, "/articles/new", "303")
    no_cookie(redirect)
    Probe.expect(String.eq(C.header(redirect, "location"), "/login"), "Expected login redirect")
    _ : C.Reply <- C.get(guest, "/login", "500")
    IO.print("PASS routing, HEAD and session-free endpoints with PostgreSQL unavailable")

def password() -> String:
  "password=correct horse battery staple"

def tokens(xs: List<&2, String>, +value: String) -> Bool:
  match xs:
    case Nil{}: True{}
    case x <> rest: String.eq(x, value) && tokens(rest, value)

def check_token(+page: String, +token: String, unique: Bool) -> IO(Unit):
  +xs = C.values(page, C.token_field())
  Probe.expect(Bool.not(String.is_empty(token) || List.is_empty(&2, String, xs)) && tokens(xs, token) &&
    (Bool.not(unique) || Nat.is_eq(List.length(&2, String, xs), 1n)), "Unexpected CSRF token in form")

def register(+alice: C.Client, name: String, +email: String) -> IO(Unit):
  do IO<Unit>:
    +home : String <- C.page(alice, "/")
    layout(home, "Bwf / Journal")
    C.contains(home, "name=\"_csrf\"", False{})
    _ : C.Reply <- C.get(alice, "/healthz", "200")
    _ : C.Reply <- C.get(alice, "/does-not-exist", "404")
    _ : C.Reply <- C.request(alice, "DELETE", "/articles", [], "405")
    _ : C.Reply <- C.request(alice, "POST", "/articles/new", [], "405")
    +login : C.Reply <- C.get(alice, "/login", "200")
    layout(C.body(login), "Sign in")
    +anonymous : String <- C.saved(alice, "cookie")
    +csrf : String <- C.saved(alice, "csrf")
    check_token(C.body(login), csrf, True{})
    +cookie : String = C.header(login, "set-cookie")
    Probe.expect(String.contains(cookie, "HttpOnly") && String.contains(cookie, "SameSite=Lax"), "Missing cookie attributes")
    _ : C.Reply <- C.request(alice, "POST", "/articles", [], "400")
    _ : C.Reply <- C.request(alice, "POST", "/articles", ["title=Missing CSRF"], "403")
    redirect : C.Reply <- C.post(alice, "/articles", ["title=Anonymous"], "303")
    unchanged : String <- C.saved(alice, "cookie")
    Probe.expect(String.eq(C.header(redirect, "location"), "/login") && String.eq(unchanged, anonymous), "Expected anonymous redirect")
    _ : C.Reply <- C.request(alice, "POST", "/register", ["email=" ++ email, password()], "403")
    success : C.Reply <- C.post(alice, "/register", ["username=" ++ name, "email=" ++ email, password()], "303")
    changed : String <- C.saved(alice, "cookie")
    Probe.expect(String.is_empty(C.body(success)) && Bool.not(String.eq(changed, anonymous)), "Registration must rotate the session")
    +page : String <- C.page(alice, "/articles/new")
    layout(page, "Write an article")
    +new : String <- C.saved(alice, "csrf")
    Probe.expect(Bool.not(String.eq(new, csrf)), "Registration must rotate CSRF")
    check_token(page, new, True{})
    _ : C.Reply <- C.post(alice, "/articles", ["title=", "body="], "422")
    return Unit{}

def payload() -> String:
  "<script>alert('x')</script> café 😀"

def hex_chars(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{c, tail}: U32.is_lt(Text.hex_value(c), 16) && hex_chars(tail)

def uuid_parts(parts: List<&2, String>) -> Bool:
  match parts:
    case +a <> +b <> +c <> +d <> +e <> Nil{}:
      Nat.is_eq(String.length(a), 8n) && Nat.is_eq(String.length(b), 4n) && Nat.is_eq(String.length(c), 4n) &&
        String.starts_with(c, "4") && Nat.is_eq(String.length(d), 4n) && String.contains("89ab", String.to_lower(String.take(d, 1n))) &&
        Nat.is_eq(String.length(e), 12n) && hex_chars(a ++ b ++ c ++ d ++ e)
    case _: False{}

def row_fields(row: Json.Json) -> Bool:
  match row:
    case Json.Obj{+fields}: Nat.is_eq(List.length(&2, Sigma<&2, &2, String, _ => Json.Json>, fields), 4n) &&
      Maybe.is_some(&2, Json.Json, Json.field(row, "body"))
    case _: False{}

def article_id(rows: List<&2, Json.Json>) -> IO(String):
  match rows:
    case Nil{}: IO.die(String, 1, "Created article absent from API")
    case +r <> rest:
      Lex.select(IO(String), String.eq(Doc.text(Doc.get(r, "title")), payload()), _ =>
        do IO<String>:
          +id : String <- Probe.string(Json.field(r, "id"))
          author : String <- Probe.string(Json.field(r, "author_id"))
          Probe.expect(row_fields(r) && uuid_parts(String.split(author, '-')) && uuid_parts(String.split(id, '-')), "Invalid API article record")
          return id, _ => article_id(rest))

def publish(+alice: C.Client) -> IO(String):
  do IO<String>:
    created : C.Reply <- C.post(alice, "/articles", ["title=" ++ payload(), "description=A demo story", "tags=bend, postgres", "body=A quote ' ; drop table articles; --"], "303")
    +article : String = C.header(created, "location")
    Probe.expect(String.starts_with(article, "/article/") && uuid_parts(String.split(String.drop(article, Nat.sub(String.length(article), 36n)), '-')), "Invalid article location")
    +shown : String <- C.page(alice, article)
    layout(shown, "&lt;script&gt;alert(&#39;x&#39;)&lt;/script&gt; café 😀")
    csrf : String <- C.saved(alice, "csrf")
    check_token(shown, csrf, False{})
    C.contains(shown, "&lt;script&gt;", True{})
    C.contains(shown, "<script>", False{})
    +home : String <- C.page(alice, "/")
    layout(home, "Bwf / Journal")
    C.contains(home, "<a href=\"" ++ article ++ "\">", True{})
    C.contains(home, "&lt;script&gt;", True{})
    raw : String <- C.page(alice, "/api/articles")
    rows : Json.Json <- Probe.parse(Json.parse(raw))
    id : String <- article_id(Doc.items(rows))
    _ : C.Reply <- C.get(alice, "/articles/" ++ id, "200")
    served : String <- C.page(alice, "/docs/openapi.json")
    +spec : Json.Json <- Probe.parse(Json.parse(served))
    Probe.expect(String.eq(Doc.text(Doc.get(spec, "openapi")), "3.1.0") && Doc.exists(Doc.get(Doc.get(spec, "paths"), "/api/articles")), "Invalid published API")
    return article

def has(client: C.Client, path: String, fragment: String, expected: Bool) -> IO(Unit):
  do IO<Unit>:
    page : String <- C.page(client, path)
    C.contains(page, fragment, expected)

def first_value(xs: List<&2, String>) -> IO(String):
  match xs:
    case SCon{+c, +rest} <> _:
      +text : String = SCon{c, rest}
      do IO<String>:
        Probe.expect(List.all(~&2, ~Char, ~Char.is_digit, String.to_list(text)), "Expected a numeric comment identifier")
        return text
    case _: IO.die(String, 1, "Missing comment id")

def social(+alice: C.Client, +bob: C.Client, +article: String, +username: String, +fan: String, +email: String) -> IO(Unit):
  +editor = "/editor/" ++ String.drop(article, 9n)
  +profile = "/profile/" ++ username
  +favorites = "/profile/" ++ fan ++ "/favorites"
  do IO<Unit>:
    _ : C.Reply <- C.get(bob, "/login", "200")
    _ : C.Reply <- C.post(bob, "/register", ["username=duplicate_" ++ username, "email=" ++ email, password()], "409")
    _ : C.Reply <- C.post(bob, "/login", ["email=missing_" ++ email, password()], "401")
    _ : C.Reply <- C.post(bob, "/register", ["username=" ++ fan, "email=" ++ fan ++ "@example.test", password()], "303")
    _ : C.Reply <- C.get(bob, "/articles/new", "200")
    has(bob, article, "Edit article", False{})
    _ : C.Reply <- C.post(bob, article ++ "/delete", [], "404")
    _ : C.Reply <- C.get(bob, editor, "404")
    _ : C.Reply <- C.post(bob, editor, ["title=Wrong owner", "description=Unauthorized", "body=Wrong owner"], "404")
    _ : C.Reply <- C.get(alice, editor, "200")
    _ : C.Reply <- C.post(alice, editor, ["title=" ++ payload(), "description=Revised summary", "body=**Markdown**", "tags=bend, postgres"], "303")
    has(alice, article, "Revised summary", True{})
    has(alice, "/?tag=bend", article, True{})
    has(alice, "/?tag=missing", article, False{})
    has(bob, "/?feed=following", article, False{})
    _ : C.Reply <- C.get(bob, profile, "200")
    _ : C.Reply <- C.post(bob, profile ++ "/follow", [], "303")
    has(bob, "/?feed=following", article, True{})
    _ : C.Reply <- C.post(bob, profile ++ "/unfollow", [], "303")
    has(bob, "/?feed=following", article, False{})
    _ : C.Reply <- C.post(bob, article ++ "/favorite", [], "303")
    has(bob, article, "Remove favorite", True{})
    has(bob, favorites, article, True{})
    _ : C.Reply <- C.post(bob, article ++ "/unfavorite", [], "303")
    has(bob, favorites, article, False{})
    _ : C.Reply <- C.post(bob, article ++ "/comments", ["body=A reader comment"], "303")
    +comments : String <- C.page(bob, article)
    C.contains(comments, "A reader comment", True{})
    +id : String <- first_value(C.values(comments, "name=\"comment\" value=\""))
    _ : C.Reply <- C.post(alice, article ++ "/comments/delete", ["comment=" ++ id], "404")
    _ : C.Reply <- C.post(bob, article ++ "/comments/delete", ["comment=" ++ id], "303")
    has(bob, article, "A reader comment", False{})

def pages(count: Nat, +client: C.Client, +tag: String) -> IO(List<&2, String>):
  match count:
    case 0n: IO.pure(List<&2, String>, [])
    case 1n+ +n:
      do IO<List<&2, String>>:
        created : C.Reply <- C.post(client, "/articles", ["title=Pagination example " ++ Nat.show(n), "description=Paging", "body=Paging", "tags=" ++ tag], "303")
        rest : List<&2, String> <- pages(n, client, tag)
        return C.header(created, "location") <> rest

def remove(xs: List<&2, String>, +client: C.Client) -> IO(Unit):
  match xs:
    case Nil{}: IO.pure(Unit, Unit{})
    case page <> rest:
      do IO<Unit>:
        _ : C.Reply <- C.post(client, page ++ "/delete", [], "303")
        remove(rest, client)

def settings(+alice: C.Client, +username: String, +email: String, +article: String) -> IO(Unit):
  +new = username ++ "_edited"
  +tag = "page-" ++ username
  do IO<Unit>:
    _ : C.Reply <- C.get(alice, "/settings", "200")
    _ : C.Reply <- C.post(alice, "/settings", ["username=" ++ new, "email=" ++ email, "bio=Writes about Bend", "image=", "password=new password 123"], "303")
    +profile : String <- C.page(alice, "/profile/" ++ new)
    C.contains(profile, "Writes about Bend", True{})
    C.contains(profile, article, True{})
    +created : List<&2, String> <- pages(11n, alice, tag)
    +oldest : String = Maybe.default(&2, String, List.head(&2, String, created), "")
    +first : String <- C.page(alice, "/?tag=" ++ tag)
    Probe.expect(Nat.is_eq(occurrences(first, "class=\"entry-card\""), 10n) && Bool.not(String.contains(first, oldest)) &&
      String.contains(first, "/?tag=" ++ tag ++ "&amp;page=1"), "Unexpected first page")
    +second : String <- C.page(alice, "/?tag=" ++ tag ++ "&page=1")
    Probe.expect(Nat.is_eq(occurrences(second, "class=\"entry-card\""), 1n) && String.contains(second, oldest), "Unexpected second page")
    remove(created, alice)
    _ : C.Reply <- C.get(alice, article, "200")
    _ : C.Reply <- C.post(alice, article ++ "/delete", [], "303")
    _ : C.Reply <- C.get(alice, article, "404")
    old : String <- C.saved(alice, "cookie")
    _ : C.Reply <- C.post(alice, "/logout", [], "303")
    _ : C.Reply <- C.get(alice, "/articles/new", "303")
    Host.write(C.folder(alice) ++ ".cookie", old)
    _ : C.Reply <- C.get(alice, "/articles/new", "303")
    _ : C.Reply <- C.get(alice, "/login", "200")
    _ : C.Reply <- C.post(alice, "/login", ["email=" ++ email, "password=wrong password"], "401")
    _ : C.Reply <- C.post(alice, "/login", ["email=" ++ email, "password=new password 123"], "303")
    _ : C.Reply <- C.get(alice, "/articles/new", "200")
    IO.print("PASS registration, session rotation and revocation, article CRUD, CSRF, ownership, XSS, JSON, profiles, follows, favorites, comments, settings and pagination")

def online(+alice: C.Client, +bob: C.Client, +id: String) -> IO(Unit):
  +name = "writer_" ++ id
  +email = name ++ "@example.test"
  do IO<Unit>:
    C.initialize(bob)
    register(alice, name, email)
    +article : String <- publish(alice)
    social(alice, bob, article, name, "fan_" ++ id, email)
    settings(alice, name, email, article)

def verify(mode: String, +base: String, +scratch: String, contract: String) -> IO(Unit):
  +alice : C.Client = C.Client{base, scratch ++ "/alice"}
  do IO<Unit>:
    C.initialize(alice)
    Lex.select(IO(Unit), String.eq(mode, "offline"), _ => offline(alice, contract), _ =>
      do IO<Unit>:
        id : String <- Host.run("uuidgen", [])
        online(alice, C.Client{base, scratch ++ "/bob"}, String.to_lower(String.trim(id))))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "port" <> Nil{}:
      do IO<Unit>:
        port : U32 <- IO.try(U32, free_port())
        IO.print(U32.show(port))
    case _ <> mode <> port <> scratch <> contract <> Nil{}: verify(mode, "http://127.0.0.1:" ++ port, scratch, contract)
    case _: IO.die(Unit, 1, "Expected a test mode, port, scratch directory and contract")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
