import Base
import bend-web-framework@0.1.1.0/Url.bend as Url
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Form.bend as Form
import ./form-controls.yaml as Api

def editor() -> Html.Html:
  <form method="post" action="/edit">
    <select name="tags" multiple><option value="a">A</option><option value="b">B</option></select>
    <input name="flag" type="checkbox" />
    <input name="priority" type="number" />
  </form>

def describe(errors: List<&2,Form.FieldError<Api.EditBody>>) -> String:
  match errors:
    case Nil{}: ""
    case Form.FieldError{name,_} <> rest: "[" ++ name ++ "]" ++ describe(rest)

def inspect(submission: Form.Submission<Api.EditBody>) -> String:
  match submission:
    case Form.Accepted{Api.EditBody{Url.Values{_,tags},Some{True{}},_,None{},None{}}}: "accepted " ++ Nat.show(Nat.add(1n,List.length(&2,Api.EditBodyTags,tags)))
    case Form.Accepted{_}: "accepted"
    case Form.Rejected{_,errors}: describe(errors)

def submit(fields: List<&2,Text.Field>) -> String:
  inspect(Form.submission(~Api.EditBody,Api.decode_EditBody,Api.inspect_EditBody,fields))

def main() -> String:
  Html.render(editor()) ++ " " ++ submit([Text.Field{"tags","a"},Text.Field{"tags","b"},Text.Field{"flag","true"},Text.Field{"replacement",""}])
    ++ " missing " ++ submit([]) ++ " invalid " ++ submit([Text.Field{"replacement",""},Text.Field{"other","x"},Text.Field{"tags","z"},Text.Field{"flag","on"},Text.Field{"priority","4"}])
    ++ " duplicate " ++ submit([Text.Field{"tags","a"},Text.Field{"replacement",""},Text.Field{"replacement",""}])
    ++ " short " ++ submit([Text.Field{"tags","a"},Text.Field{"replacement","abc"},Text.Field{"note",""}])
