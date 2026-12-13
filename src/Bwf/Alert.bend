import Base
import ../../libs/html/Html.bend as Html
import ../../libs/http/Text.bend as Text

type Message is Data:
  Success{text: String}
  Error{text: String}

def render(message: Message, attributes: List<&2, Text.Field>) -> Html.Html:
  match message:
    case Success{text}: Html.Element{"section", Text.Field{"role", "status"} <> attributes, [Html.BwfTextNode{text}]}
    case Error{text}: Html.Element{"section", Text.Field{"role", "alert"} <> attributes, [Html.BwfTextNode{text}]}
