import Base
import ../../libs/json/Json.bend as Json
import ./Client.bend as C
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def free_port() -> IO(Result<&1, &1, U32 & String, U32>):
  import "./port.c"

def occurrences(page: String, key: String) -> Nat:
  List.length(&2, String, C.values(page, key))

def layout(+page: String, title: String) -> IO(Unit):
  Probe.expect(String.starts_with(page, "<!doctype html><html data-bwf-root=\"routes\" lang=\"en\" hx-boost=\"true\">") &&
    Nat.is_eq(occurrences(page, "<!doctype html>"), 1n) && Nat.is_eq(occurrences(page, "<main "), 1n) &&
    Nat.is_eq(occurrences(page, "<nav lang=\"en\" aria-label=\"Main navigation\""), 1n) &&
    String.contains(page, "<title>" ++ title ++ "</title>") && String.contains(page, "<link rel=\"stylesheet\" href=\"/static/app.css\">"), "Incorrect Journal layout")

def no_cookie(r: C.Reply) -> IO(Unit):
  Probe.expect(String.is_empty(C.header(r, "set-cookie")), "Unexpected session cookie")

def bad_queries(xs: List<&2, String>, +guest: C.Client) -> IO(Unit):
  match xs:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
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

def vary_htmx(headers: String) -> String:
  headers ++ ", HX-Request, HX-History-Restore-Request, HX-Boosted, HX-Target"

def error_pages(+guest: C.Client) -> IO(Unit):
  do IO<Unit>:
    +missing : C.Reply <- C.get(guest, "/does-not-exist", "404")
    Probe.expect(String.eq(C.header(missing, "vary"), "Accept-Language, Accept") && String.contains(C.body(missing), "<title>Page not found · Journal</title>"), "Expected the Journal 404 view")
    +json : C.Reply <- C.request_with_headers(guest, "GET", "/does-not-exist", [], ["Accept: application/json"], "404")
    Probe.expect(String.eq(C.header(json, "content-type"), "application/json; charset=utf-8") &&
      String.eq(C.body(json), "{\"statusCode\":404,\"message\":\"Not found\"}"), "Expected a JSON 404")
    plain : C.Reply <- C.request_with_headers(guest, "GET", "/does-not-exist", [], ["Accept: text/plain"], "404")
    Probe.expect(String.eq(C.body(plain), "Not found"), "Expected a plain-text fallback")
    empty : C.Reply <- C.request_with_headers(guest, "GET", "/does-not-exist", [], ["Accept: application/xml"], "404")
    Probe.expect(String.is_empty(C.body(empty)), "Expected a 404 with an empty body")
    +failure : C.Reply <- C.get(guest, "/login", "500")
    +page : String = C.body(failure)
    Probe.expect(String.contains(page, "<title>Journal unavailable</title>") &&
      Bool.not(String.contains(page, "Main navigation")) && String.eq(C.header(failure, "vary"), vary_htmx("Accept-Language, Accept")), "Expected the standalone Journal 500 view")

def offline(+guest: C.Client) -> IO(Unit):
  do IO<Unit>:
    +health : C.Reply <- C.get(guest, "/healthz", "200")
    no_cookie(health)
    Probe.expect(String.eq(C.body(health), "ok"), "Unexpected health response")
    +head : C.Reply <- C.request(guest, "HEAD", "/healthz", [], "200")
    Probe.expect(String.is_empty(C.body(head)) && String.eq(C.header(head, "content-length"), "2"), "Invalid HEAD response")
    _ : C.Reply <- C.get(guest, "/api/articles", "404")
    _ : C.Reply <- C.get(guest, "/docs/openapi.json", "404")
    +swagger : C.Reply <- C.get(guest, "/docs", "200")
    no_cookie(swagger)
    +page : String = C.body(swagger)
    Probe.expect(String.starts_with(page, "<!doctype html><html lang=\"en\" hx-boost=\"true\">") &&
      Nat.is_eq(occurrences(page, "<!doctype html>"), 1n), "Invalid standalone Swagger document")
    C.contains(page, "<title>API documentation</title>", True{})
    C.contains(page, "id=\"swagger-ui\" data-openapi=", True{})
    C.contains(page, "/static/swagger-ui/swagger-ui.css", True{})
    C.contains(page, "/static/app.css", False{})
    C.contains(page, "aria-label=\"Main navigation\"", False{})
    C.contains(page, "&quot;/healthz&quot;", True{})
    C.contains(page, "&quot;securitySchemes&quot;", True{})
    C.contains(page, "&quot;bwf_session&quot;", True{})
    C.contains(page, "&quot;security&quot;", True{})
    C.contains(page, "x-bwf-access", False{})
    C.contains(page, "A published Journal article with favorite information for the signed-in reader.", True{})
    C.contains(page, "Public identifier used in the article URL.", True{})
    C.contains(page, "data-submit-methods=\"GET\"", True{})
    _ : C.Reply <- C.request(guest, "HEAD", "/static/swagger-ui/swagger-ui.css", [], "200")
    _ : C.Reply <- C.request(guest, "HEAD", "/static/swagger-ui/swagger-ui-bundle.js", [], "200")
    _ : C.Reply <- C.request(guest, "HEAD", "/static/swagger-ui/swagger-ui-init.js", [], "200")
    bad_queries(["page=wrong", "page=4294967296", "page=0&page=1", "feed=typo"], guest)
    +css : C.Reply <- C.get(guest, "/static/app.css", "200")
    no_cookie(css)
    +styles : String = C.body(css)
    Probe.expect(String.eq(C.header(css, "content-type"), "text/css; charset=utf-8") && String.contains(styles, ".flex{display:flex}") &&
      String.contains(styles, "[data-slot=field]") && String.contains(styles, ".whitespace-pre-wrap{white-space:pre-wrap}") &&
      Bool.not(String.contains(styles, "@import \"tailwindcss")), "Unexpected Tailwind stylesheet")
    error_pages(guest)
    method : C.Reply <- C.request(guest, "PUT", "/login", [], "405")
    Probe.expect(allowed(C.header(method, "allow")), "Invalid Allow header")
    +redirect : C.Reply <- C.get(guest, "/editor", "303")
    no_cookie(redirect)
    Probe.expect(String.eq(C.header(redirect, "location"), "/login"), "Expected login redirect")
    plain : C.Reply <- C.request_with_headers(guest, "GET", "/healthz", [], ["Accept: image/png"], "200")
    Probe.expect(Bool.not(String.contains(C.header(plain, "vary"), "Accept")), "A fixed response must ignore the HTML/JSON preference")
    unavailable : C.Reply <- C.request_with_headers(guest, "GET", "/article/unknown", [], ["Accept: application/xml"], "406")
    Probe.expect(String.eq(C.header(unavailable, "vary"), "Accept"), "Expected negotiation before opening a database session")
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

def register(+alice: C.Client, +name: String, +email: String) -> IO(Unit):
  do IO<Unit>:
    +home : String <- C.page(alice, "/")
    layout(home, "Bwf / Journal")
    C.contains(home, "name=\"_csrf\"", False{})
    _ : C.Reply <- C.get(alice, "/healthz", "200")
    _ : C.Reply <- C.get(alice, "/does-not-exist", "404")
    _ : C.Reply <- C.request(alice, "DELETE", "/articles", [], "405")
    _ : C.Reply <- C.request(alice, "POST", "/editor", [], "405")
    _ : C.Reply <- C.get(alice, "/articles/new", "404")
    +login : C.Reply <- C.get(alice, "/login", "200")
    layout(C.body(login), "Sign in")
    +anonymous : String <- C.saved(alice, "cookie")
    +csrf : String <- C.saved(alice, "csrf")
    check_token(C.body(login), csrf, True{})
    +cookie : String = C.header(login, "set-cookie")
    Probe.expect(String.contains(cookie, "HttpOnly") && String.contains(cookie, "SameSite=Lax"), "Missing cookie attributes")
    _ : C.Reply <- C.request(alice, "POST", "/articles", [], "415")
    _ : C.Reply <- C.request(alice, "POST", "/articles", ["title=Missing CSRF"], "403")
    redirect : C.Reply <- C.post(alice, "/articles", ["title=Anonymous"], "303")
    unchanged : String <- C.saved(alice, "cookie")
    Probe.expect(String.eq(C.header(redirect, "location"), "/login") && String.eq(unchanged, anonymous), "Expected anonymous redirect")
    _ : C.Reply <- C.request(alice, "POST", "/register", ["email=" ++ email, password()], "403")
    +register_page : C.Reply <- C.request_with_headers(alice, "GET", "/register", [], ["Accept-Language: fr-CA"], "200")
    C.contains(C.body(register_page), "<title>Créer un compte</title>", True{})
    C.contains(C.body(register_page), "data-bwf-layout=", True{})
    C.contains(C.header(register_page, "vary"), "Accept-Language", True{})
    +account : List<&2,String> = ["_csrf=" ++ csrf, "username=" ++ name, "email=" ++ email, password()]
    _ : C.Reply <- C.request_with_headers(alice, "POST", "/register", account, ["BWF-Validate: *", "BWF-Validate: username"], "400")
    +preview : C.Reply <- C.request_with_headers(alice, "POST", "/register", account, ["BWF-Validate: *"], "200")
    Probe.expect(String.starts_with(C.body(preview),"<form") && String.is_empty(C.header(preview, "location")), "Expected the registration form without a redirect")
    +localized : C.Reply <- C.request_with_headers(alice, "POST", "/register", ["_csrf=" ++ csrf, "password=abc"],
      ["Accept: application/json", "Accept-Language: fr-CA", "BWF-Validate: password"], "200")
    C.contains(C.body(localized), "\"code\":\"too_short\"", True{})
    C.contains(C.body(localized), "8 caractères", True{})
    C.contains(C.body(localized), "abc", False{})
    success : C.Reply <- C.post(alice, "/register", ["username=" ++ name, "email=" ++ email, password()], "303")
    changed : String <- C.saved(alice, "cookie")
    Probe.expect(String.is_empty(C.body(success)) && Bool.not(String.eq(changed, anonymous)), "Registration must rotate the session")
    +page : String <- C.page(alice, "/editor")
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

def negotiation(+client: C.Client, +article: String) -> IO(Unit):
  do IO<Unit>:
    +html : C.Reply <- C.request_with_headers(client, "GET", article, [], ["Accept: */*"], "200")
    Probe.expect(String.eq(C.header(html, "vary"), vary_htmx("Accept-Language, Accept")) && String.starts_with(C.header(html, "content-type"), "text/html"),
      "Expected negotiated localized HTML to vary on Accept-Language and Accept")
    +french : C.Reply <- C.request_with_headers(client, "GET", article, [], ["Accept-Language: en;q=0.3, fr-CA;q=0.8"], "200")
    C.contains(C.body(french), "lang=\"fr\"", True{})
    C.contains(C.body(french), "Navigation principale", True{})
    C.contains(C.body(french), "Écrire", True{})
    +json : C.Reply <- C.request_with_headers(client, "GET", article, [], ["Accept: text/html;q=0.4, application/json"], "200")
    Probe.expect(String.eq(C.header(json, "vary"), vary_htmx("Accept")) && String.starts_with(C.header(json, "content-type"), "application/json"),
      "Unexpected Vary or content type for JSON")
    C.contains(C.body(json), "\"favoritesCount\":0", True{})
    C.contains(C.body(json), "\"tagList\":[\"bend\",\"postgres\"]", True{})
    C.contains(C.body(json), "<!doctype html>", False{})
    +old_path : String = "/articles/" ++ String.drop(article, String.length("/article/"))
    _ : C.Reply <- C.get(client, old_path, "404")
    _ : C.Reply <- C.delete(client, old_path, "404")
    +head : C.Reply <- C.request_with_headers(client, "HEAD", article, [], ["Accept: application/json"], "200")
    Probe.expect(String.is_empty(C.body(head)) && String.eq(C.header(head, "content-length"), C.header(json, "content-length")) &&
      String.starts_with(C.header(head, "content-type"), "application/json"), "Expected HEAD metadata for the JSON representation")
    rejected : C.Reply <- C.request_with_headers(client, "GET", article, [], ["Accept: application/xml"], "406")
    Probe.expect(String.eq(C.header(rejected, "vary"), "Accept"), "Expected Vary on a negotiation failure")
    IO.print("PASS article HTML and typed JSON negotiation, HEAD, 406 and retired aliases")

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
    negotiation(alice, article)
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

def pages(count: Nat, +client: C.Client, +tag: String) -> IO(List<&2, String>):
  match count:
    case 0n:
      do IO<List<&2, String>>:
        return []
    case 1n+ +n:
      do IO<List<&2, String>>:
        created : C.Reply <- C.post(client, "/articles", ["title=Pagination example " ++ Nat.show(n), "description=Paging", "body=Paging", "tags=" ++ tag], "303")
        rest : List<&2, String> <- pages(n, client, tag)
        return C.header(created, "location") <> rest

def remove(xs: List<&2, String>, +client: C.Client) -> IO(Unit):
  match xs:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case +page <> rest:
      do IO<Unit>:
        token : String <- C.saved(client, "csrf")
        +deleted : C.Reply <- C.request_with_headers(client, "DELETE", page, [], ["X-CSRF-Token: " ++ token, "Accept: application/json"], "204")
        Probe.expect(String.is_empty(C.body(deleted)) && String.is_empty(C.header(deleted, "location")) &&
          String.contains(C.header(deleted, "vary"), "Accept"), "JSON DELETE must return an empty 204 without redirect")
        _ : C.Reply <- C.get(client, page, "404")
        remove(rest, client)

def publish_json(+client: C.Client) -> IO(Unit):
  do IO<Unit>:
    token : String <- C.saved(client, "csrf")
    +created : C.Reply <- C.request_with_headers(client, "POST", "/articles",
      ["_csrf=" ++ token, "title=JSON publication", "description=Example", "body=Example"], ["Accept: application/json"], "201")
    body : Json.Json <- Probe.parse(Json.parse(C.body(created)))
    +slug : String = Doc.text(Doc.get(body, "slug"))
    Probe.expect(String.starts_with(C.header(created, "content-type"), "application/json") &&
      String.starts_with(slug, "json-publication-"), "Expected a published article slug in the JSON response")
    +path : String = "/article/" ++ slug
    page : String <- C.page(client, path)
    C.contains(page, "JSON publication", True{})
    remove([path], client)

def login_validation(+client: C.Client, +email: String) -> IO(Unit):
  do IO<Unit>:
    +csrf : String <- C.saved(client, "csrf")
    +preview : C.Reply <- C.request_with_headers(client, "POST", "/login", ["_csrf=" ++ csrf, "email=invalid"],
      ["BWF-Validate: email", "Accept: application/json", "Accept-Language: fr"], "200")
    C.contains(C.body(preview), "\"code\":\"email_invalid\"", True{})
    C.contains(C.body(preview), "Saisissez une adresse électronique valide", True{})
    C.contains(C.body(preview), "password", False{})
    +checked : C.Reply <- C.request_with_headers(client, "POST", "/login", ["_csrf=" ++ csrf, "email=" ++ email, password()],
      ["BWF-Validate: *"], "200")
    Probe.expect(String.is_empty(C.header(checked, "location")) && String.starts_with(C.body(checked), "<form"), "Preview must not sign in")
    +invalid : C.Reply <- C.post(client, "/login", ["email=invalid", "password=secret-login-test"], "422")
    layout(C.body(invalid), "Sign in")
    C.contains(C.body(invalid), "value=\"invalid\"", True{})
    C.contains(C.body(invalid), "data-bwf-error-for=\"email\"", True{})
    C.contains(C.body(invalid), "secret-login-test", False{})
    +unchecked : C.Reply <- C.request_with_headers(client, "POST", "/login",
      ["_csrf=" ++ csrf, "email=" ++ email, "password=incorrect-login-test"],
      ["BWF-Validate: *", "Accept: application/json"], "200")
    C.contains(C.body(unchecked), "\"valid\":true", True{})
    +wrong : C.Reply <- C.request_with_headers(client, "POST", "/login",
      ["_csrf=" ++ csrf, "email=" ++ email, "password=incorrect-login-test"],
      ["Accept: application/json", "Accept-Language: fr"], "422")
    +unknown : C.Reply <- C.request_with_headers(client, "POST", "/login",
      ["_csrf=" ++ csrf, "email=missing_" ++ email, password()],
      ["Accept: application/json", "Accept-Language: fr"], "422")
    Probe.expect(String.eq(C.body(wrong), C.body(unknown)), "Both login failures must give the same response")
    C.contains(C.body(wrong), "\"field\":\"password\"", True{})
    C.contains(C.body(wrong), "\"code\":\"invalid_credentials\"", True{})
    C.contains(C.body(wrong), "Adresse e-mail ou mot de passe incorrect.", True{})
    C.contains(C.body(wrong), "incorrect-login-test", False{})
    guest : C.Reply <- C.get(client, "/editor", "303")
    Probe.expect(String.eq(C.header(guest, "location"), "/login"), "Failed login must leave the session anonymous")

def social(+alice: C.Client, +bob: C.Client, +article: String, +username: String, +fan: String, +email: String) -> IO(Unit):
  +editor = "/editor/" ++ String.drop(article, 9n)
  +profile = "/profile/" ++ username
  +favorites = "/profile/" ++ fan ++ "/favorites"
  do IO<Unit>:
    guest : C.Reply <- C.get(bob, article ++ "/comments", "303")
    Probe.expect(String.eq(C.header(guest, "location"), "/login"), "The comment form requires sign-in")
    _ : C.Reply <- C.get(bob, "/login", "200")
    +rejected : C.Reply <- C.post(bob, "/register", ["username=duplicate_" ++ username, "email=" ++ email, password()], "422")
    layout(C.body(rejected), "Create an account")
    C.contains(C.body(rejected), "Already have an account?", True{})
    C.contains(C.body(rejected), "data-bwf-layout=", True{})
    login_validation(bob, email)
    _ : C.Reply <- C.post(bob, "/login", ["email=" ++ email, "password="], "422")
    _ : C.Reply <- C.post(bob, "/register", ["username=" ++ fan, "email=" ++ fan ++ "@example.test", password()], "303")
    _ : C.Reply <- C.get(bob, "/editor", "200")
    has(bob, article, "Edit article", False{})
    token : String <- C.saved(bob, "csrf")
    +json_error : C.Reply <- C.request_with_headers(bob, "DELETE", article, [],
      ["X-CSRF-Token: " ++ token, "Accept: application/json"], "404")
    Probe.expect(String.eq(C.header(json_error, "content-type"), "application/json; charset=utf-8") &&
      String.eq(C.body(json_error), "{\"statusCode\":404,\"message\":\"Not found\"}"), "Expected JSON for an unauthorized DELETE")
    +denied_delete : C.Reply <- C.delete(bob, article, "404")
    layout(C.body(denied_delete), "Page not found · Journal")
    C.contains(C.header(denied_delete, "vary"), "Accept", True{})
    denied : C.Reply <- C.get(bob, editor, "404")
    C.contains(C.body(denied), "<title>Page not found · Journal</title>", True{})
    refused : C.Reply <- C.post(bob, editor, ["title=Wrong owner", "description=Unauthorized", "body=Wrong owner"], "404")
    C.contains(C.body(refused), "<title>Page not found · Journal</title>", True{})
    _ : C.Reply <- C.get(alice, editor, "200")
    +token : String <- C.saved(alice, "csrf")
    +invalid : C.Reply <- C.request_with_headers(alice, "POST", editor,
      ["_csrf=" ++ token, "title=  ", "description=Keep my draft", "body=Draft"], ["HX-Request: true"], "422")
    C.contains(C.body(invalid), "Keep my draft", True{})
    C.contains(C.body(invalid), "Enter a title", True{})
    C.contains(C.body(invalid), "<html", False{})
    edited : C.Reply <- C.request_with_headers(alice, "POST", editor,
      ["_csrf=" ++ token, "title=Changed title", "description=Edited", "body=Article"], ["HX-Request: true"], "200")
    Probe.expect(String.eq(C.header(edited, "hx-location"), article), "HTMX edit changed the article URL")
    saved : C.Reply <- C.post(alice, editor, ["title=" ++ payload(), "description=Revised summary", "body=**Markdown**", "tags=bend, postgres"], "303")
    Probe.expect(String.eq(C.header(saved, "location"), article), "Edit changed the article URL")
    has(alice, article, "Revised summary", True{})
    has(alice, "/?tag=bend", article, True{})
    has(alice, "/?tag=missing", article, False{})
    has(bob, "/?feed=following", article, False{})
    _ : C.Reply <- C.get(bob, profile, "200")
    _ : C.Reply <- C.post(bob, profile ++ "/follow", [], "204")
    has(bob, "/?feed=following", article, True{})
    +tag : String = "combined-" ++ username
    +more : List<&2, String> <- pages(11n, alice, tag)
    +filtered : String <- C.page(bob, "/?tag=" ++ tag ++ "&feed=following")
    C.contains(filtered, "/?tag=" ++ tag ++ "&amp;feed=following&amp;page=1", True{})
    has(bob, "/?tag=" ++ tag ++ "&feed=following&page=1", article, False{})
    remove(more, alice)
    _ : C.Reply <- C.delete(bob, profile ++ "/follow", "204")
    has(bob, "/?feed=following", article, False{})
    missing : C.Reply <- C.post(bob, article ++ "-missing/favorite", [], "404")
    C.contains(C.body(missing), "<title>Page not found · Journal</title>", True{})
    _ : C.Reply <- C.delete(bob, article ++ "-missing/favorite", "404")
    +csrf : String <- C.saved(bob, "csrf")
    _ : C.Reply <- C.request_with_headers(bob, "POST", article ++ "/favorite", ["_csrf=" ++ csrf], ["BWF-Validate: *"], "400")
    has(bob, favorites, article, False{})
    _ : C.Reply <- C.post(bob, article ++ "/favorite", [], "204")
    _ : C.Reply <- C.request_with_headers(bob, "POST", article ++ "/favorite", ["_csrf=" ++ csrf], ["HX-Request: true"], "204")
    has(bob, article, "Remove favorite", True{})
    has(bob, favorites, article, True{})
    _ : C.Reply <- C.delete(bob, article ++ "/favorite", "204")
    _ : C.Reply <- C.request_with_headers(bob, "DELETE", article ++ "/favorite", [], ["HX-Request: true", "X-CSRF-Token: " ++ csrf], "204")
    has(bob, favorites, article, False{})
    +story : String <- C.page(bob, article)
    C.contains(story, "hx-get=\"" ++ article ++ "/comments\"", True{})
    C.contains(story, "id=\"article-body\"", False{})
    +form : String <- C.page(bob, article ++ "/comments")
    layout(form, "Write a comment")
    C.contains(form, "action=\"" ++ article ++ "/comments\"", True{})
    C.contains(form, "Revised summary", False{})
    +invalid_comment : C.Reply <- C.post(bob, article ++ "/comments", ["body=   "], "422")
    +page : String = C.body(invalid_comment)
    layout(page, "Write a comment")
    C.contains(page, "Revised summary", False{})
    C.contains(page, ">   </textarea>", True{})
    C.contains(page, "<ui-field-error", True{})
    C.contains(page, "data-bwf-error-for=\"body\"", True{})
    C.contains(page, "Write a comment of 1 to 20,000 characters", True{})
    Probe.expect(Nat.is_eq(occurrences(page, "id=\"article-body\""), 1n), "Expected a single comment form")
    # Only the INSERT needs an existing article. Validation checks the submitted text.
    _ : C.Reply <- C.post(bob, article ++ "-missing/comments", ["body= "], "422")
    _ : C.Reply <- C.request_with_headers(bob, "POST", article ++ "-missing/comments",
      ["_csrf=" ++ csrf, "body= "], ["HX-Request: true"], "422")
    _ : C.Reply <- C.request_with_headers(bob, "POST", article ++ "-missing/comments",
      ["_csrf=" ++ csrf, "body=ok"], ["BWF-Validate: body"], "200")
    +fragment : C.Reply <- C.request_with_headers(bob, "POST", article ++ "/comments",
      ["_csrf=" ++ csrf, "body= "], ["HX-Request: true"], "422")
    C.contains(C.body(fragment), "<html", False{})
    C.contains(C.body(fragment), "<ui-field-error", True{})
    C.contains(C.body(fragment), "data-bwf-error-for=\"body\"", True{})
    +preview : C.Reply <- C.request_with_headers(bob, "POST", article ++ "/comments",
      ["_csrf=" ++ csrf, "body= "], ["BWF-Validate: body", "Accept-Language: fr"], "200")
    C.contains(C.body(preview), "<html", False{})
    C.contains(C.body(preview), "Écrivez un commentaire", True{})
    valid : C.Reply <- C.request_with_headers(bob, "POST", article ++ "/comments",
      ["_csrf=" ++ csrf, "body=Bonjour"], ["BWF-Validate: body"], "200")
    C.contains(C.body(valid), "data-bwf-error-for=\"body\"", False{})
    _ : C.Reply <- C.post(bob, article ++ "-missing/comments", ["body=A reader comment"], "404")
    _ : C.Reply <- C.post(bob, article ++ "/comments", ["body=A reader comment"], "204")
    +comments : String <- C.page(bob, article)
    C.contains(comments, "A reader comment", True{})
    +prefix : String = article ++ "/comments/"
    +id : String <- first_value(C.values(comments, "hx-delete=\"" ++ prefix))
    _ : C.Reply <- C.delete(alice, prefix ++ id, "404")
    _ : C.Reply <- C.delete(bob, article ++ "-missing/comments/" ++ id, "404")
    _ : C.Reply <- C.delete(bob, prefix ++ id, "204")
    _ : C.Reply <- C.delete(bob, prefix ++ id, "404")
    has(bob, article, "A reader comment", False{})
def settings_conflicts(+client: C.Client, +username: String, +email: String, +other: String) -> IO(Unit):
  +taken = other ++ "@example.test"
  do IO<Unit>:
    +csrf : String <- C.saved(client, "csrf")
    +own : C.Reply <- C.request_with_headers(client, "POST", "/settings",
      ["_csrf=" ++ csrf, "username=" ++ username, "email=" ++ email],
      ["BWF-Validate: *", "Accept: application/json"], "200")
    C.contains(C.body(own), "\"valid\":true", True{})
    +preview : C.Reply <- C.request_with_headers(client, "POST", "/settings",
      ["_csrf=" ++ csrf, "email=  " ++ String.to_upper(taken) ++ "  "],
      ["BWF-Validate: email", "Accept: application/json", "Accept-Language: fr"], "200")
    C.contains(C.body(preview), "\"field\":\"email\"", True{})
    C.contains(C.body(preview), "\"code\":\"email_taken\"", True{})
    C.contains(C.body(preview), "Cette adresse électronique est déjà utilisée", True{})
    C.contains(C.body(preview), "required_field", False{})
    +name_error : C.Reply <- C.post(client, "/settings", ["username=  " ++ other ++ "  ", "email=" ++ email], "422")
    layout(C.body(name_error), "Settings")
    C.contains(C.body(name_error), "data-bwf-error-for=\"username\"", True{})
    C.contains(C.body(name_error), "data-bwf-error-for=\"email\"", False{})
    C.contains(C.body(name_error), "Username already taken", True{})
    +email_error : C.Reply <- C.request_with_headers(client, "POST", "/settings",
      ["_csrf=" ++ csrf, "username=" ++ username, "email=" ++ taken, "bio=Keep my edits", "password=not-for-display"],
      ["HX-Request: true", "Accept-Language: fr"], "422")
    C.contains(C.body(email_error), "<html", False{})
    C.contains(C.body(email_error), "data-bwf-error-for=\"email\"", True{})
    C.contains(C.body(email_error), "data-bwf-error-for=\"username\"", False{})
    C.contains(C.body(email_error), "Cette adresse électronique est déjà utilisée", True{})
    C.contains(C.body(email_error), "Keep my edits", True{})
    C.contains(C.body(email_error), "not-for-display", False{})
    +both : C.Reply <- C.request_with_headers(client, "POST", "/settings",
      ["_csrf=" ++ csrf, "username=" ++ other, "email=" ++ taken], ["Accept: application/json"], "422")
    C.contains(C.body(both), "\"code\":\"username_taken\"", True{})
    C.contains(C.body(both), "\"code\":\"email_taken\"", True{})
    +unchanged : String <- C.page(client, "/settings")
    C.contains(unchanged, "value=\"" ++ username ++ "\"", True{})
    C.contains(unchanged, "value=\"" ++ email ++ "\"", True{})
    C.contains(unchanged, "Keep my edits", False{})

def settings_validation(+client: C.Client, +identity: List<&2, String>, before: String) -> IO(Unit):
  do IO<Unit>:
    +csrf : String <- C.saved(client, "csrf")
    +preview : C.Reply <- C.request_with_headers(client, "POST", "/settings", ["_csrf=" ++ csrf, "image=ftp://example.test/photo"],
      ["BWF-Validate: image", "Accept: application/json", "Accept-Language: fr"], "200")
    C.contains(C.body(preview), "\"code\":\"image_invalid\"", True{})
    C.contains(C.body(preview), "Utilisez une URL HTTP ou HTTPS", True{})
    C.contains(C.body(preview), "required_field", False{})
    +checked : C.Reply <- C.request_with_headers(client, "POST", "/settings", ("_csrf=" ++ csrf) <> "password=" <> identity,
      ["BWF-Validate: *", "Accept: application/json"], "200")
    C.contains(C.body(checked), "\"valid\":true", True{})
    account : String <- C.page(client, "/settings")
    C.contains(account, "value=\"" ++ before ++ "\"", True{})
    +invalid : C.Reply <- C.post(client, "/settings", "password=abc1234" <> "bio=Still here" <> "image=ftp://example.test/photo" <> identity, "422")
    layout(C.body(invalid), "Settings")
    C.contains(C.body(invalid), "data-bwf-error-for=\"image\"", True{})
    C.contains(C.body(invalid), "data-bwf-error-for=\"password\"", True{})
    C.contains(C.body(invalid), "Still here", True{})
    C.contains(C.body(invalid), "abc1234", False{})

def settings(+alice: C.Client, +username: String, +email: String, +article: String) -> IO(Unit):
  +new = username ++ "_edited"
  +tag = "page-" ++ username
  do IO<Unit>:
    _ : C.Reply <- C.get(alice, "/settings", "200")
    +identity : List<&2, String> = ["username=" ++ new, "email=" ++ email]
    settings_validation(alice, identity, username)
    _ : C.Reply <- C.post(alice, "/settings", ["username= .. ", "email=" ++ email], "422")
    _ : C.Reply <- C.post(alice, "/settings", ["username=  ", "email=" ++ email], "422")
    _ : C.Reply <- C.post(alice, "/settings", ["username=" ++ new, "email=invalid"], "422")
    _ : C.Reply <- C.post(alice, "/settings", "image=ftp://example.test/photo" <> identity, "422")
    _ : C.Reply <- C.post(alice, "/settings", "password=1234567" <> identity, "422")
    _ : C.Reply <- C.post(alice, "/settings", "password=" <> "password=new password 123" <> identity, "422")
    _ : C.Reply <- C.post(alice, "/settings", "password=new password 123" <> identity, "303")
    _ : C.Reply <- C.post(alice, "/settings", identity, "303")
    _ : C.Reply <- C.post(alice, "/settings", ["username=  " ++ new ++ "  ", "email=  " ++ String.to_upper(email) ++ "  ", "bio=  Writes about Bend  ", "image=", "password="], "303")
    +profile : String <- C.page(alice, "/profile/" ++ new)
    C.contains(profile, "Writes about Bend", True{})
    C.contains(profile, article, True{})
    +created : List<&2, String> <- pages(11n, alice, tag)
    +oldest : String = Maybe.default(&2, String, List.head(&2, String, created), "")
    +first : String <- C.page(alice, "/?tag=" ++ tag)
    Probe.expect(Nat.is_eq(occurrences(first, "<article "), 10n) && Bool.not(String.contains(first, oldest)) &&
      String.contains(first, "/?tag=" ++ tag ++ "&amp;page=1"), "Unexpected first page")
    +second : String <- C.page(alice, "/?tag=" ++ tag ++ "&page=1")
    Probe.expect(Nat.is_eq(occurrences(second, "<article "), 1n) && String.contains(second, oldest), "Unexpected second page")
    C.contains(first, "hx-get=\"/feed?tag=" ++ tag ++ "&amp;page=1\"", True{})
    C.contains(first, "hx-push-url=\"/?tag=" ++ tag ++ "&amp;page=1\"", True{})
    C.contains(second, "<html", True{})
    +headers : List<&2, String> = ["HX-Request: true", "HX-Target: article-feed"]
    +feed : C.Reply <- C.request_with_headers(alice, "GET", "/feed?tag=" ++ tag ++ "&page=1", [], headers, "200")
    C.contains(C.body(feed), "<html", False{})
    C.contains(C.body(feed), "id=\"article-feed\"", True{})
    C.contains(C.body(feed), oldest, True{})
    +posts : C.Reply <- C.request_with_headers(alice, "GET", "/profile/" ++ new ++ "/feed?page=1", [], headers, "200")
    C.contains(C.body(posts), oldest, True{})
    C.contains(C.body(posts), "Writes about Bend", False{})
    starred : C.Reply <- C.request_with_headers(alice, "GET", "/profile/" ++ new ++ "/feed?favorites=true", [], headers, "200")
    C.contains(C.body(starred), oldest, False{})
    _ : C.Reply <- C.get(alice, "/profile/" ++ new ++ "/feed?favorites=nope", "400")
    _ : C.Reply <- C.get(alice, "/profile/unknown-" ++ new ++ "/feed", "404")
    remove(created, alice)
    _ : C.Reply <- C.get(alice, article, "200")
    _ : C.Reply <- C.request(alice, "DELETE", article, [], "403")
    _ : C.Reply <- C.request_with_headers(alice, "DELETE", article, [], ["X-CSRF-Token: invalid"], "403")
    delete_token : String <- C.saved(alice, "csrf")
    _ : C.Reply <- C.request_with_headers(alice, "DELETE", article, [], ["X-CSRF-Token: " ++ delete_token, "Accept: application/xml"], "406")
    _ : C.Reply <- C.get(alice, article, "200")
    +deleted : C.Reply <- C.delete(alice, article, "303")
    Probe.expect(String.eq(C.header(deleted, "location"), "/") && String.contains(C.header(deleted, "vary"), "Accept"),
      "Browser DELETE must redirect to the feed")
    missing : C.Reply <- C.get(alice, article, "404")
    layout(C.body(missing), "Page not found · Journal")
    absent : C.Reply <- C.request_with_headers(alice, "GET", article, [], ["Accept: application/json"], "404")
    Probe.expect(String.eq(C.body(absent), "{\"statusCode\":404,\"message\":\"Not found\"}"), "Expected JSON for a missing article")
    old : String <- C.saved(alice, "cookie")
    _ : C.Reply <- C.post(alice, "/logout", [], "303")
    _ : C.Reply <- C.get(alice, "/editor", "303")
    Host.write(C.folder(alice) ++ ".cookie", old)
    _ : C.Reply <- C.get(alice, "/editor", "303")
    _ : C.Reply <- C.get(alice, "/login", "200")
    +denied : C.Reply <- C.post(alice, "/login", ["email=" ++ email, "password=wrong password"], "422")
    layout(C.body(denied), "Sign in")
    C.contains(C.body(denied), "Incorrect email or password.", True{})
    C.contains(C.body(denied), "data-bwf-error-for=\"password\"", True{})
    C.contains(C.body(denied), "value=\"" ++ email ++ "\"", True{})
    C.contains(C.body(denied), "wrong password", False{})
    _ : C.Reply <- C.post(alice, "/login", ["email=" ++ email, "password=new password 123"], "303")
    _ : C.Reply <- C.get(alice, "/editor", "200")
    IO.print("PASS registration, session rotation and revocation, article CRUD, CSRF, ownership, XSS, profiles, follows, favorites, comments, settings and pagination")

def search(base: String, filters: String) -> IO(String):
  Host.run("curl", ["--fail","--silent","--show-error","--request","QUERY","--json",filters,base ++ "/articles"])

def search_articles(client: C.Client, name: String, +slug: String) -> IO(Unit):
  C.Client{+base,_} = client
  +filters = "{\"authors\":[" ++ Json.quote(name) ++ "],\"tags\":[\"bend\",\"postgres\"]}"
  call = "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"searchArticles\",\"arguments\":{\"body\":" ++ filters ++ "}}}"
  do IO<Unit>:
    +rows : String <- search(base, filters)
    C.contains(rows, "\"slug\":" ++ Json.quote(slug), True{})
    future : String <- search(base, "{\"fromUnix\":4294967295}")
    C.contains(future, "\"slug\":" ++ Json.quote(slug), False{})
    past : String <- search(base, "{\"untilUnix\":0}")
    C.contains(past, "\"slug\":" ++ Json.quote(slug), False{})
    result : String <- Host.run("curl", ["--fail","--silent","--show-error","--json",call,base ++ "/mcp"])
    C.contains(result, "\"structuredContent\":" ++ String.trim(rows), True{})
    IO.print("PASS Journal QUERY and MCP return the same articles")

def online(+alice: C.Client, +bob: C.Client, +id: String) -> IO(Unit):
  +name = "writer_" ++ id
  +email = name ++ "@example.test"
  do IO<Unit>:
    C.initialize(bob)
    register(alice, name, email)
    publish_json(alice)
    +article : String <- publish(alice)
    search_articles(alice, name, String.drop(article, String.length("/article/")))
    social(alice, bob, article, name, "fan_" ++ id, email)
    settings_conflicts(alice, name, email, "fan_" ++ id)
    settings(alice, name, email, article)

def is_500(status: Json.Json) -> Bool:
  match status:
    case Json.Number{"500"}: True{}
    case _: False{}

# The offline test requests /login with PostgreSQL unavailable.
def check_log(lines: List<&2, String>, +failed: List<&2, String>, linked: Bool) -> IO(Unit):
  match lines:
    case Nil{}: Probe.expect(linked, "Expected a correlated internal error and HTTP 500 for /login")
    case line <> rest:
      do IO<Unit>:
        +row : Json.Json <- Probe.parse(Json.parse(line))
        +event : String = Doc.text(Doc.get(row, "event_name"))
        +id : String = Doc.text(Doc.get(row, "request_id"))
        +login : Bool = String.eq(Doc.text(Doc.get(row, "http.route")), "/login")
        internal : Bool = String.eq(event, "server.error") && login && Bool.not(String.is_empty(id))
        complete : Bool = String.eq(event, "http.request.completed") && login &&
          is_500(Doc.get(row, "http.response.status_code")) && List.contains(~String, ~String.eq, failed, id)
        check_log(rest, Text.choose(List<&2, String>, internal, id <> failed, failed), linked || complete)

def offline_logs(+guest: C.Client, scratch: String) -> IO(Unit):
  do IO<Unit>:
    _ : C.Reply <- C.get(guest, "/unknown-route-private-marker?secret=private-marker", "404")
    offline(guest)
    log : String <- Host.read(scratch ++ "/server.log")
    +content : String = String.trim_end(log)
    Probe.expect(Bool.not(String.contains(content, "private-marker")), "Request data leaked into the server log")
    check_log(String.lines(content), [], False{})

def verify(mode: String, +base: String, +scratch: String) -> IO(Unit):
  +alice : C.Client = C.Client{base, scratch ++ "/alice"}
  do IO<Unit>:
    C.initialize(alice)
    Lex.select(IO(Unit), String.eq(mode, "offline"), _ => offline_logs(alice, scratch), _ =>
      do IO<Unit>:
        id : String <- Host.run("uuidgen", [])
        online(alice, C.Client{base, scratch ++ "/bob"}, String.to_lower(String.trim(id))))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "port" <> Nil{}:
      do IO<Unit>:
        port : U32 <- IO.try(U32, free_port())
        IO.print(U32.show(port))
    case _ <> mode <> port <> scratch <> Nil{}: verify(mode, "http://127.0.0.1:" ++ port, scratch)
    case _: IO.die(Unit, 1, "Expected a test mode, port and scratch directory")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
