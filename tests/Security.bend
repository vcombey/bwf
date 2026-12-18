import Base
import ../libs/http/Text.bend as Text
import ../libs/html/Html.bend as Html
import ../src/Bwf/Auth.bend as Auth
import ../src/Bwf/Crypto.bend as Crypto
import ../src/Bwf/Csrf.bend as Csrf

def check(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ label)
    case False{}: IO.die(Unit, 1, "FAIL " ++ label)

def malformed(value: Maybe<&2, Auth.PasswordHash>) -> Bool:
  match value:
    case None{}: True{}
    case _: False{}

def verify_hash(+encoded: String) -> IO(Unit):
  do IO<Unit>:
    check(malformed(Auth.decode_hash(encoded ++ "$extra")) &&
      malformed(Auth.decode_hash("scrypt$32768$8$1$0123456789abcdef$" ++ String.repeat("g", 128n))) &&
      malformed(Auth.decode_hash("scrypt$16384$8$1$0123456789abcdef$" ++ String.repeat("0", 128n))), "Reject malformed password hashes")
    correct : Bool <- Auth.verify_stored(Auth.Password{"a sufficiently long password"}, Auth.decode_hash(encoded))
    check(correct, "scrypt verification")
    wrong : Bool <- Auth.verify("wrong password", encoded)
    check(Bool.not(wrong), "scrypt rejects wrong password")

def form_page(method: String, action: String, children: List<&2, Html.Html>) -> Html.Html:
  Html.Element{"form", [Text.Field{"method", method}, Text.Field{"action", action}], children}

def has_token(page: Html.Html) -> Bool:
  String.contains(Html.render(Csrf.protect_page(Some{"token"}, page)), "name=\"_csrf\" value=\"token\"")

def check_form_tokens() -> IO(Unit):
  do IO<Unit>:
    check(has_token(form_page("post", "/local", [])), "local POST receives a CSRF field")
    check(Bool.not(has_token(form_page("get", "/local", []))), "GET forms stay free of CSRF fields")
    check(Bool.not(has_token(form_page("post", "https://example.test/submit", []))), "external POST stays free of CSRF fields")
    check(Bool.not(has_token(form_page("post", "https://example.test/submit", [form_page("post", "/local", [])]))), "nested forms cannot send the token to an external parent")
    check(Bool.not(has_token(form_page("post", "/local", [
      Html.Element{"button", [Text.Field{"formaction", "https://example.test/submit"}], []}
    ]))), "external submit overrides stay free of CSRF fields")
    check(Bool.not(has_token(Html.Fragment{[
      Html.Void{"base", [Text.Field{"href", "https://example.test/"}]},
      form_page("post", "/local", [])
    ]})), "external base URL stays free of CSRF fields")

def main() -> IO(Unit):
  do IO<Unit>:
    hash : String <- IO.try(String, Auth.hash("a sufficiently long password"))
    verify_hash(hash)
    equal : Bool <- Crypto.equal("abcdef", "abcdeg")
    check(Bool.not(equal), "constant-time token comparison")
    digest : String <- IO.try(String, Crypto.hmac("key", "The quick brown fox jumps over the lazy dog"))
    check(String.eq(digest, "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8"), "HMAC-SHA256 known vector")
    check_form_tokens()
