import Base
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Text.bend as Text

def field_error(message: String) -> Html.Html:
  <span data-slot="field-error">{message}</span>
