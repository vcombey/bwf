import Base
import ../../openapi.yaml as Api
import Bwf.Text as Text

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def prepare(input: Api.ArticleForm) -> Maybe<&2, Api.ArticleForm>:
  Api.ArticleForm{raw_title, raw_description, +body, +tags} = input
  +title = String.trim(raw_title)
  +description = String.trim(raw_description)
  valid = valid_length(title, 200n) && valid_length(description, 1000n)
    && valid_length(body, 20000n) && Nat.is_le(String.length(Text.value_or(tags, "")), 1024n)
  Text.choose(Maybe<&2, Api.ArticleForm>, valid, Some{Api.ArticleForm{title, description, body, tags}}, None{})
