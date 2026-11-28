import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller

type ArticleDraft is Data:
  ArticleDraft{title: String, description: String, body: String, tags: String}

def normalized(title: String, description: String, body: String, tags: Maybe<&2, String>) -> ArticleDraft:
  ArticleDraft{String.trim(title), String.trim(description), body, Text.value_or(tags, "")}

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def valid(input: ArticleDraft) -> Bool:
  ArticleDraft{title, description, body, tags} = input
  valid_length(title, 200n) && valid_length(description, 1000n) && valid_length(body, 20000n) && Nat.is_le(String.length(tags), 1024n)

def redirect_article(result: Sql.Outcome(Api.ArticleSlug)) -> Api.ArticleWriteResponse:
  match result:
    case Done{slug}: Api.ArticleWrite303{Contract.To{Api.target_article(slug)}}
    case Fail{_}: Api.ArticleWrite500{"Request failed"}

def saved(result: Sql.Outcome(Maybe<&2, String>)) -> Api.ArticleWriteResponse:
  match result:
    case Done{Some{slug}}: redirect_article(Api.make_ArticleSlug(slug))
    case Done{None{}}: Api.ArticleWrite404{"Article not found or not owned by you"}
    case Fail{_}: Api.ArticleWrite500{"Request failed"}

def invalid_article() -> IO(Api.ArticleWriteResponse):
  IO.pure(Api.ArticleWriteResponse, Api.ArticleWrite422{"Title, description and body are required and must fit their length limits"})

def publish(ok: Bool, context: Controller.SignedIn, input: ArticleDraft) -> IO(Api.ArticleWriteResponse):
  match ok:
    case False{}: invalid_article()
    case True{}:
      Controller.SignedIn{database, author, _} = context
      ArticleDraft{+title, description, body, tags} = input
      do IO<Api.ArticleWriteResponse>:
        article <- sql(database) """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return saved(article)

def action(context: Controller.SignedIn, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  Api.ArticleForm{title, description, body, tags} = input
  +form = normalized(title, description, body, tags)
  publish(valid(form), context, form)

def edit_valid(ok: Bool, context: Controller.SignedIn, slug: String, input: ArticleDraft) -> IO(Api.ArticleWriteResponse):
  match ok:
    case False{}: invalid_article()
    case True{}:
      Controller.SignedIn{database, author, _} = context
      ArticleDraft{title, description, body, tags} = input
      do IO<Api.ArticleWriteResponse>:
        article <- sql(database) """
          UPDATE articles SET title = ${title}, description = ${description}, body = ${body},
            tags = journal_tags(${tags}), updated_at = now()
          WHERE slug = ${slug} AND author_id = ${author}
          RETURNING slug
        """
        return saved(article)

def update(context: Controller.SignedIn, slug: Api.ArticleSlug, input: Api.ArticleForm) -> IO(Api.ArticleWriteResponse):
  Api.ArticleForm{title, description, body, tags} = input
  +form = normalized(title, description, body, tags)
  edit_valid(valid(form), context, Api.encode_ArticleSlug(slug), form)
