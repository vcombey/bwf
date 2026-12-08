import Base
import ../libs/http/Text.bend as Text
import ../libs/html/Html.bend as Html
import ./HtmlComponent.bend as Component

def headline(title: String) -> Html.Html:
  caption = title
  <h2>{caption}</h2>

def frame(body: Html.Html) -> Html.Html:
  <aside>{body}</aside>

def card(+title: String, url: String) -> Html.Html:
  heading = headline(title)
  <>
    <article class="card">
      {heading}
      {Component.emphasis(title)}
      {frame(headline(title))}
      <a href={url}>Lire &amp; partager</a>
      <p>{Component.text(title)}</p>
    </article>
    <input name="title" required />
  </>

def assert_rendered(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS HTML inline markup, fragments, holes and escaping")
    case False{}: IO.die(Unit, 1, "Unexpected HTML output")

def main() -> IO(Unit):
  rendered = Html.render(card("<title>", "/article?x=\"a\"&y=1"))
  assert_rendered(String.eq(rendered,
    "<article class=\"card\"><h2>&lt;title&gt;</h2><strong>&lt;title&gt;</strong><aside><h2>&lt;title&gt;</h2></aside><a href=\"/article?x=&quot;a&quot;&amp;y=1\">Lire &amp; partager</a><p>&lt;title&gt;</p></article><input name=\"title\" required=\"required\">"))
