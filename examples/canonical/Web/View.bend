import Base
import ../../../libs/http/Text.bend as Text
import ../../../libs/html/Html.bend as Html
import ../../../src/Bwf/Session.bend as Session
import ../Application/Queries.bend as Queries

def link(url: String, label: String) -> Html.Html:
  Html.Element{"a", [Text.Field{"href", url}], [Html.Text{label}]}

def input(name: String, kind: String, label: String) -> Html.Html:
  Html.Element{"label", [], [Html.Text{label}, Html.Void{"input", [Text.Field{"name", name}, Text.Field{"type", kind}, Text.Field{"required", "required"}]}]}

def hidden(session: Session.Session) -> Html.Html:
  Html.Void{"input", [Text.Field{"type", "hidden"}, Text.Field{"name", "_csrf"}, Text.Field{"value", Session.csrf_token(session)}]}

def button(label: String) -> Html.Html:
  Html.Element{"button", [Text.Field{"type", "submit"}], [Html.Text{label}]}

def layout(title: String, children: List<&2, Html.Html>) -> String:
  Html.render(Html.page(title, [
    Html.Element{"style", [], [Html.Trusted{"body{font:17px/1.6 system-ui;background:#f4f3ed;color:#202721;max-width:880px;margin:3rem auto;padding:0 1.5rem}nav{display:flex;gap:1.5rem;align-items:center;border-bottom:1px solid #b8c2b9;padding-bottom:1rem}a{color:#275640}h1{font-size:3rem;letter-spacing:-.05em;line-height:1.15}article,form{background:white;border:1px solid #d4dbd3;border-radius:12px;padding:1.5rem;margin:1.5rem 0}label{display:block;margin:1rem 0}input,textarea{box-sizing:border-box;display:block;width:100%;padding:.7rem;font:inherit;border:1px solid #929e93;border-radius:6px}button{background:#275640;color:white;padding:.7rem 1.2rem;border:0;border-radius:6px;font:inherit;cursor:pointer}pre{white-space:pre-wrap}small{color:#526354}"}]},
    Html.Element{"nav", [Text.Field{"aria-label", "Main navigation"}], [link("/", "Bwf / Journal"), link("/articles/new", "Write"), link("/login", "Account"), link("/api/articles", "JSON"), link("/docs/openapi.json", "OpenAPI")]},
    Html.Element{"main", [], children}]))

def cards(rows: List<&2, Queries.ListArticlesRow>) -> List<&2, Html.Html>:
  match rows:
    case Nil{}: []
    case Queries.ListArticlesRow{id, title, body, author} <> rest:
      Html.Element{"article", [], [Html.Element{"h2", [], [link("/articles/" ++ Text.encode(id), title)]}, Html.Element{"p", [], [Html.Text{String.take(body, 180n)}]}]} <> cards(rest)

def home(rows: List<&2, Queries.ListArticlesRow>) -> String:
  layout("Bwf / Journal", [Html.Element{"small", [], [Html.Text{"BEND WEB FRAMEWORK · NATIVE / POSTGRESQL"}]}, Html.Element{"h1", [], [Html.Text{"A small framework.\nA real application."}]}, Html.Element{"p", [], [Html.Text{"Typed routes, generated SQL contracts and HTML rendered in Bend."}]}, Html.Fragment{cards(rows)}])

def editor(session: Session.Session) -> String:
  layout("Write an article", [Html.Element{"h1", [], [Html.Text{"Write an article"}]}, Html.Element{"form", [Text.Field{"action", "/articles"}, Text.Field{"method", "post"}], [hidden(session), input("title", "text", "Title"), Html.Element{"label", [], [Html.Text{"Body"}, Html.Element{"textarea", [Text.Field{"name", "body"}, Text.Field{"rows", "8"}], []}]}, button("Publish")]}])

def account(+session: Session.Session) -> String:
  layout("Account", [Html.Element{"h1", [], [Html.Text{"Your account"}]},
    Html.Element{"form", [Text.Field{"action", "/login"}, Text.Field{"method", "post"}], [Html.Element{"h2", [], [Html.Text{"Sign in"}]}, hidden(session), input("email", "email", "Email"), input("password", "password", "Password"), button("Sign in")]},
    Html.Element{"form", [Text.Field{"action", "/register"}, Text.Field{"method", "post"}], [Html.Element{"h2", [], [Html.Text{"Create an account"}]}, hidden(session), input("email", "email", "Email"), input("password", "password", "Password (at least 12 characters)"), button("Create account")]},
    Html.Element{"form", [Text.Field{"action", "/logout"}, Text.Field{"method", "post"}], [hidden(session), button("Sign out")]}])

def article(row: Queries.FindArticleRow, session: Session.Session) -> String:
  Queries.FindArticleRow{+id, +title, body, author} = row
  layout(title, [Html.Element{"h1", [], [Html.Text{title}]}, Html.Element{"pre", [], [Html.Text{body}]},
    Html.Element{"form", [Text.Field{"action", "/articles/" ++ Text.encode(id) ++ "/delete"}, Text.Field{"method", "post"}], [hidden(session), button("Delete article")]}])
