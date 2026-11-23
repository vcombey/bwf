import Base

def bool_text(flag: Bool) -> String:
  match flag:
    case True{}:
      "true"
    case False{}:
      "false"

def text_field(value: String) -> Maybe<&2, String>:
  match value:
    case SCon{Chr{49}, rest}:
      Some{rest}
    case _:
      None{}

def parse_bool(value: Maybe<&2, String>) -> Maybe<&2, Bool>:
  match value:
    case None{}:
      None{}
    case Some{flag}:
      Some{String.eq(flag, "t")}

def bool_field(value: String) -> Maybe<&2, Bool>:
  parse_bool(text_field(value))
