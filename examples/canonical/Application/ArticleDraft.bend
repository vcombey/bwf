import Base
import ./Journal.openapi.yaml as Api
import ../../../libs/http/Text.bend as Text

type ArticleDraft is Data:
  ArticleDraft{title: String, description: String, body: String, tags: String}

def normalized(input: Api.ArticleForm) -> ArticleDraft:
  Api.ArticleForm{title, description, body, tags} = input
  ArticleDraft{String.trim(title), String.trim(description), body, Text.value_or(tags, "")}

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def valid(input: ArticleDraft) -> Bool:
  ArticleDraft{title, description, body, tags} = input
  valid_length(title, 200n) && valid_length(description, 1000n) && valid_length(body, 20000n) && Nat.is_le(String.length(tags), 1024n)
