import Base
import ../routes/layout.bend as App
import bend-web-framework@0.1.1.0/Html.bend as Html

def verify(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS layout renders page content")
    case False{}: IO.die(Unit, 1, "Missing page content")

def main() -> IO(Unit):
  page = App.layout(<h1>Example</h1>)
  verify(String.contains(Html.render(page), "<h1>Example</h1>"))
