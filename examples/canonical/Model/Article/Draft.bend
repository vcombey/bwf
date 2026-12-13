import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Text.bend as Text

type Blank is Data:
  Blank{}

def BusinessError(field: GenApi.ArticleFormField) -> Data:
  match field:
    case GenApi.ArticleFormFieldTitle{}: Blank
    case GenApi.ArticleFormFieldDescription{}: Blank
    case GenApi.ArticleFormFieldBody{}: Blank
    case GenApi.ArticleFormFieldTags{}: Empty

def trimmed(~A: Data, result: Result<&2, &2, String, A>) -> IO(Result<&2, &2, Blank, A>):
  match result:
    case Fail{_}:
      do IO<Result<&2, &2, Blank, A>>:
        return Fail{Blank{}}
    case Done{value}:
      do IO<Result<&2, &2, Blank, A>>:
        return Done{value}

def title(value: GenApi.ArticleFormTitle) -> IO(Result<&2, &2, Blank, GenApi.ArticleFormTitle>):
  trimmed(~GenApi.ArticleFormTitle, GenApi.make_ArticleFormTitle(String.trim(GenApi.encode_ArticleFormTitle(value))))

def description(value: GenApi.ArticleFormDescription) -> IO(Result<&2, &2, Blank, GenApi.ArticleFormDescription>):
  trimmed(~GenApi.ArticleFormDescription, GenApi.make_ArticleFormDescription(String.trim(GenApi.encode_ArticleFormDescription(value))))

# Indentation and trailing spaces are significant in Markdown.
def body(markdown: GenApi.ArticleFormBody) -> IO(Result<&2, &2, Blank, GenApi.ArticleFormBody>):
  +value = markdown
  do IO<Result<&2, &2, Blank, GenApi.ArticleFormBody>>:
    return Text.choose(Result<&2, &2, Blank, GenApi.ArticleFormBody>,
      String.is_empty(String.trim(GenApi.encode_ArticleFormBody(value))), Fail{Blank{}}, Done{value})

def tags(value: Maybe<&2, GenApi.ArticleFormTags>) -> String:
  match value:
    case None{}: ""
    case Some{items}: GenApi.encode_ArticleFormTags(items)
