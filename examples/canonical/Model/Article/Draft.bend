import Base
import ../../openapi.yaml as Api
import Bwf.Text as Text
import Bwf.Form as Form

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def fields(input: Api.ArticleForm) -> List<&2, Text.Field>:
  Api.ArticleForm{title, description, body, tags} = input
  [Text.Field{"title",Api.encode_ArticleFormTitle(title)}, Text.Field{"description",description},
   Text.Field{"body",body}, Text.Field{"tags",Text.value_or(tags,"")}]

def errors(input: Api.ArticleForm) -> List<&2, Form.FieldError<Api.ArticleForm>>:
  Api.ArticleForm{title, description, body, tags} = input
  List.concat(&2,Form.FieldError<Api.ArticleForm>,[
    Form.when_invalid(~Api.ArticleForm,Bool.not(String.is_empty(String.trim(Api.encode_ArticleFormTitle(title)))),Api.error_ArticleForm(Api.ArticleFormFieldTitle{},"Enter a title")),
    Form.when_invalid(~Api.ArticleForm,valid_length(String.trim(description),1000n),Api.error_ArticleForm(Api.ArticleFormFieldDescription{},"Enter a description of up to 1,000 characters")),
    Form.when_invalid(~Api.ArticleForm,valid_length(body,20000n),Api.error_ArticleForm(Api.ArticleFormFieldBody{},"Enter article text of up to 20,000 characters")),
    Form.when_invalid(~Api.ArticleForm,Nat.is_le(String.length(Text.value_or(tags,"")),1024n),Api.error_ArticleForm(Api.ArticleFormFieldTags{},"Use up to 1,024 characters for tags"))])

def prepare(input: Api.ArticleForm) -> Maybe<&2, Api.ArticleForm>:
  Api.ArticleForm{+title, +description, +body, +tags} = input
  valid = List.is_empty(&2,Form.FieldError<Api.ArticleForm>,errors(Api.ArticleForm{title,description,body,tags}))
  Text.choose(Maybe<&2,Api.ArticleForm>,valid,Some{Api.ArticleForm{title,String.trim(description),body,tags}},None{})
