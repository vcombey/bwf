import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Text.bend as Text

type Blank is Data:
  Blank{}

def BusinessError(field: Gen.ArticleFormField) -> Data:
  match field:
    case Gen.ArticleFormFieldTitle{}: Blank
    case Gen.ArticleFormFieldDescription{}: Blank
    case Gen.ArticleFormFieldBody{}: Blank
    case Gen.ArticleFormFieldTags{}: Empty

def trimmed(~A: Data, result: Result<&2, &2, String, A>) -> IO(Result<&2, &2, Blank, A>):
  match result:
    case Fail{_}:
      do IO<Result<&2, &2, Blank, A>>:
        return Fail{Blank{}}
    case Done{value}:
      do IO<Result<&2, &2, Blank, A>>:
        return Done{value}

def CommentBusinessError(field: Gen.CommentFormField) -> Data:
  Blank

def comment(value: Gen.CommentFormBody) -> IO(Result<&2, &2, Blank, Gen.CommentFormBody>):
  trimmed(~Gen.CommentFormBody, Gen.make_CommentFormBody(String.trim(Gen.encode_CommentFormBody(value))))

def title(value: Gen.ArticleFormTitle) -> IO(Result<&2, &2, Blank, Gen.ArticleFormTitle>):
  trimmed(~Gen.ArticleFormTitle, Gen.make_ArticleFormTitle(String.trim(Gen.encode_ArticleFormTitle(value))))

def description(value: Gen.ArticleFormDescription) -> IO(Result<&2, &2, Blank, Gen.ArticleFormDescription>):
  trimmed(~Gen.ArticleFormDescription, Gen.make_ArticleFormDescription(String.trim(Gen.encode_ArticleFormDescription(value))))

# Indentation and trailing spaces are significant in Markdown.
def body(markdown: Gen.ArticleFormBody) -> IO(Result<&2, &2, Blank, Gen.ArticleFormBody>):
  +value = markdown
  do IO<Result<&2, &2, Blank, Gen.ArticleFormBody>>:
    return Text.choose(Result<&2, &2, Blank, Gen.ArticleFormBody>,
      String.is_empty(String.trim(Gen.encode_ArticleFormBody(value))), Fail{Blank{}}, Done{value})
