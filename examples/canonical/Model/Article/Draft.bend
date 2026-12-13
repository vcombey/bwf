import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Form.bend as Form

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def fields(input: GenApi.ArticleForm) -> List<&2, Text.Field>:
  GenApi.ArticleForm{title, description, body, tags} = input
  [Text.Field{"title",GenApi.encode_ArticleFormTitle(title)}, Text.Field{"description",description},
   Text.Field{"body",body}, Text.Field{"tags",Text.value_or(tags,"")}]

def errors(input: GenApi.ArticleForm) -> List<&2, Form.FieldError<GenApi.ArticleForm>>:
  GenApi.ArticleForm{title, description, body, tags} = input
  List.concat(&2,Form.FieldError<GenApi.ArticleForm>,[
    Form.when_invalid(~GenApi.ArticleForm,Bool.not(String.is_empty(String.trim(GenApi.encode_ArticleFormTitle(title)))),GenApi.error_ArticleForm(GenApi.ArticleFormFieldTitle{},"Enter a title")),
    Form.when_invalid(~GenApi.ArticleForm,valid_length(String.trim(description),1000n),GenApi.error_ArticleForm(GenApi.ArticleFormFieldDescription{},"Enter a description of up to 1,000 characters")),
    Form.when_invalid(~GenApi.ArticleForm,valid_length(body,20000n),GenApi.error_ArticleForm(GenApi.ArticleFormFieldBody{},"Enter article text of up to 20,000 characters")),
    Form.when_invalid(~GenApi.ArticleForm,Nat.is_le(String.length(Text.value_or(tags,"")),1024n),GenApi.error_ArticleForm(GenApi.ArticleFormFieldTags{},"Use up to 1,024 characters for tags"))])

def prepare(input: GenApi.ArticleForm) -> Maybe<&2, GenApi.ArticleForm>:
  GenApi.ArticleForm{+title, +description, +body, +tags} = input
  valid = List.is_empty(&2,Form.FieldError<GenApi.ArticleForm>,errors(GenApi.ArticleForm{title,description,body,tags}))
  Text.choose(Maybe<&2,GenApi.ArticleForm>,valid,Some{GenApi.ArticleForm{title,String.trim(description),body,tags}},None{})
