import Base
import ./generated/bwf_html.bend as Html
import ./generated/query_published_notes.bend as Notes
import ./generated/view_note.bend as Note

def display(rows: List<&2, Notes.Row>) -> IO(Unit):
  match rows:
    case []:
      IO.print("No matching notes.")
    case Notes.Row{heading, body} <> _:
      Html.print_html(Note.render(Html.optional_text(heading), Html.optional_text(body)))

def main() -> IO(Unit):
  do IO<Unit>:
    rows : List<&2, Notes.Row> <- Notes.run(Notes.Params{True{}})
    display(rows)
