import Base

@unsafe
def pieces(+document: String) -> List<&2, String>:
  match document:
    case SNil{}: []
    case _: String.quote(String.take(document, 256n)) <> pieces(String.drop(document, 256n))

def function(document: String) -> String:
  "def document_json() -> String:\n  String.join([" ++ String.join(pieces(document), ",\n    ") ++ "], \"\")"
