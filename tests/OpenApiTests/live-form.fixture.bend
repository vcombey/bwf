import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Form.bend as Form
import ./live-form.yaml as Api

def editor() -> Html.Html:
  <form method="post" action="/edit">
    <input name="tags" />
    <input name="pin" type="password" />
    <input name="count" type="number" hx-post="/edit" hx-headers='{"BWF-Validate":"tags,count"}' />
  </form>

def draft(input: Api.EditInput, raw: Api.EditValues) -> String:
  match input raw:
    case Api.EditInput{Form.Valid{_}, Form.Invalid{_}, Form.Unchecked{}} Api.EditValues{tags, numbers}:
      String.join(tags, ",") ++ " " ++ String.join(numbers, ",")
    case _ _: "wrong"

def render(prepared: Form.Prepared<Api.EditInput,Api.EditValues>) -> String:
  Form.Prepared{input,values} = prepared
  Html.render(editor()) ++ " " ++ draft(input, values)

def limits(short: Result<&2,&2,Api.EditBodyPinError,Api.EditBodyPin>,
           long: Result<&2,&2,Api.EditBodyPinError,Api.EditBodyPin>,
           valid: Result<&2,&2,Api.EditBodyPinError,Api.EditBodyPin>) -> String:
  match short long valid:
    case Fail{Api.EditBodyPinTooShort{4n}} Fail{Api.EditBodyPinTooLong{6n}} Done{_}: " typed"
    case _ _ _: "wrong"

def state(view: Api.EditView<Api.no_Edit_errors>) -> String:
  match view:
    case Api.EditView{Form.Field{_,Form.Unseen{}},Form.Field{_,Form.Unseen{}},Form.Secret{Form.Failed{Form.Broken{Form.Constraint{Api.EditBodyPinTooShort{4n}}}}}}: " secret"
    case _: "wrong"

def view(prepared: Form.Prepared<Api.EditInput,Api.EditValues>) -> String:
  Form.Prepared{input,values} = prepared
  state(Api.view_Edit(~Api.no_Edit_errors,input,values,[]))

def main() -> String:
  fields : List<&2,Text.Field> = [Text.Field{"tags","one"}, Text.Field{"tags","two"}, Text.Field{"count","oops"}]
  render(Api.prepare_Edit(fields,Form.Preview{["tags","count"]},[])) ++
    limits(Api.refine_EditBodyPin("abc"),Api.refine_EditBodyPin("abcdefg"),Api.refine_EditBodyPin("😀abc")) ++
    view(Api.prepare_Edit([Text.Field{"pin","abc"}],Form.Preview{["pin"]},[]))
