import Base
import ./Journal.openapi.yaml as Api
import ../../../libs/http/Text.bend as Text

def normalized(input: Api.ArticleForm) -> Api.ArticleForm:
  Api.ArticleForm{title, description, body, tags} = input
  Api.ArticleForm{String.trim(title), String.trim(description), body, tags}

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def valid(input: Api.ArticleForm) -> Bool:
  Api.ArticleForm{title, description, body, tags} = input
  valid_length(title, 200n) && valid_length(description, 1000n) && valid_length(body, 20000n) && Nat.is_le(String.length(Text.value_or(tags, "")), 1024n)
