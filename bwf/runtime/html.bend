import Base

type Html is Data:
  Html{markup: String}

def escape(s: String) -> String:
  match s:
    case SNil{}:
      ""
    case SCon{Chr{c}, rest}:
      match c:
        case 38:
          "&amp;" ++ escape(rest)
        case 60:
          "&lt;" ++ escape(rest)
        case 62:
          "&gt;" ++ escape(rest)
        case _:
          SCon{Chr{c}, escape(rest)}

def print_html(html: Html) -> IO(Unit):
  match html:
    case Html{markup}:
      IO.print(markup)

def optional_text(value: Maybe<&2, String>) -> String:
  match value:
    case None{}:
      ""
    case Some{s}:
      s
