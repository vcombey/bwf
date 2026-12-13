import Base
import ./Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Accept.bend as Accept
import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Form.bend as Form
import bend-web-framework@0.1.0.0/Http.bend as Http
import bend-web-framework@0.1.0.0/Route.bend as Route
import bend-web-framework@0.1.0.0/Sql.bend as Sql
import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Url.bend as Url

import ./Model/Article/Draft.bend as Draft
import ./routes/articles/post.bend as ArticleCreate
import ./routes/article/_slug/comments/_comment/delete.bend as CommentRemove
import ./routes/editor/_slug/post.bend as ArticleUpdate
import ./routes/Feed.bend as Feed

# Article and account input

law whitespace_title_is_rejected:
  for description: String
  for body: String
  for tags: Maybe<&2, String>
  {Draft.prepare(GenApi.ArticleForm{GenApi.ArticleFormTitle{" \t\n",Unit{}}, description, body, tags}) == None{} : Maybe<&2, GenApi.ArticleForm>}

def rejected_publication(format: Accept.Representation, fragment: Bool, +input: GenApi.ArticleForm) -> IO(GenApi.ArticlePublicationResponse<format>):
  do IO<GenApi.ArticlePublicationResponse<format>>:
    return ArticleCreate.rejected(format,fragment,Draft.fields(input),Draft.errors(input))

law invalid_draft_cannot_publish:
  for context: Controller.SignedIn
  for format: Accept.Representation
  for fragment: Bool
  for input: GenApi.ArticleForm
  for invalid: {None{} == Draft.prepare(input) : Maybe<&2, GenApi.ArticleForm>}
  {ArticleCreate.action(context, format, fragment, Form.Accepted{input})
    == rejected_publication(format, fragment, input) : IO(GenApi.ArticlePublicationResponse<format>)}

law blank_draft_field_is_rejected:
  for value: String
  for maximum: Nat
  for blank: {"" == String.trim(value) : String}
  {Draft.valid_length(value, maximum) == False{} : Bool}

law oversized_draft_field_is_rejected:
  for value: String
  for maximum: Nat
  for oversized: {False{} == Nat.is_le(String.length(value), maximum) : Bool}
  {Draft.valid_length(value, maximum) == False{} : Bool}

law email_requires_at_sign:
  for email: String
  for missing_at: {False{} == String.contains(email, "@") : Bool}
  {GenApi.valid_Email(email) == False{} : Bool}

law unchecked_password_cannot_register:
  for name: GenApi.AccountUsername
  for email: GenApi.Email
  {GenApi.assemble_Register(GenApi.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Unchecked{}})
    == None{} : Maybe<&2, GenApi.Registration>}

law rejected_password_cannot_register:
  for name: GenApi.AccountUsername
  for email: GenApi.Email
  for reason: Form.Problem<GenApi.NewPasswordError>
  {GenApi.assemble_Register(GenApi.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Invalid{reason}})
    == None{} : Maybe<&2, GenApi.Registration>}

law password_requires_eight_characters:
  for password: String
  for too_short: {False{} == Nat.is_ge(String.length(password), 8n) : Bool}
  {GenApi.valid_NewPassword(password) == False{} : Bool}

law password_limits_length_to_256_characters:
  for password: String
  for too_long: {False{} == Nat.is_le(String.length(password), 256n) : Bool}
  {GenApi.valid_NewPassword(password) == False{} : Bool}

# Generated routes and feed navigation

law article_new_is_reserved_on_plural_route:
  {GenApi.valid_ArticleAddress("new") == False{} : Bool}

law article_slug_cannot_be_a_dot_segment:
  {(GenApi.valid_ArticleSlug(".") || GenApi.valid_ArticleSlug("..")) == False{} : Bool}

law slug_codec_round_trips:
  for value: String
  for proof: Url.Proof(GenApi.valid_ArticleSlug(value))
  {GenApi.decode_ArticleSlug(GenApi.encode_ArticleSlug(GenApi.ArticleSlug{value, proof}))
    == Done{GenApi.ArticleSlug{value, proof}} : Result<&2, &2, String, GenApi.ArticleSlug>}

def slug_text(slug: GenApi.ArticleSlug) -> String:
  GenApi.ArticleSlug{value, _} = slug
  value

law article_slug_encoding_is_injective:
  for left: GenApi.ArticleSlug
  for right: GenApi.ArticleSlug
  for same: {GenApi.encode_ArticleSlug(left) == GenApi.encode_ArticleSlug(right) : String}
  {slug_text(left) == slug_text(right) : String}

law article_link_agrees_with_route_encoder:
  for slug: GenApi.ArticleSlug
  {Route.path_to(GenApi.ArticlePath, GenApi.route_article(), GenApi.ArticlePath{slug})
    == Done{GenApi.path_article(slug)} : Result<&2, &2, String, String>}

def escaped_slug() -> GenApi.ArticleSlug:
  GenApi.ArticleSlug{"café / +?%", Unit{}}

law escaped_article_link_round_trips:
  for headers: List<&2, Text.Field>
  {Route.match_path(GenApi.ArticlePath, GenApi.route_article(), Http.Request{"GET", GenApi.path_article(escaped_slug()), [], headers, ""})
    == Done{GenApi.ArticlePath{escaped_slug()}} : Result<&2, &2, String, GenApi.ArticlePath>}

law first_feed_page_has_no_previous_link:
  for destination: GenApi.Destination
  {Feed.previous(destination, 0) == Html.Fragment{[]} : Html.Html}

law last_allowed_feed_page_has_no_next_link:
  for destination: GenApi.Destination
  {Feed.next(destination, 99999, True{}) == Html.Fragment{[]} : Html.Html}

# Response decisions, given the result reported by the database

law absent_article_update_yields_not_found:
  for slug: GenApi.ArticleSlug
  {ArticleUpdate.article_saved(slug, None{}) == GenApi.ArticleEdit404{"Article not found or not owned by you"} : GenApi.ArticleEditResponse}

law article_update_redirects_to_saved_slug:
  for slug: GenApi.ArticleSlug
  {ArticleUpdate.article_saved(slug, Some{GenApi.encode_ArticleSlug(slug)})
    == GenApi.ArticleEdit303{Contract.To{GenApi.ToArticle{slug}}} : GenApi.ArticleEditResponse}

law zero_deleted_comments_yields_not_found:
  for fragment: Bool
  for slug: GenApi.ArticleSlug
  {CommentRemove.comment_response(Done{Sql.Integer{"0"}}, fragment, slug)
    == GenApi.Comment404{"Article or comment not found"} : GenApi.CommentResponse}

law htmx_comment_delete_returns_no_content:
  for slug: GenApi.ArticleSlug
  {CommentRemove.comment_response(Done{Sql.Integer{"1"}}, True{}, slug) == GenApi.Comment204{} : GenApi.CommentResponse}

law json_is_never_an_htmx_fragment:
  for request: Http.Request
  {Contract.html_fragment(Accept.Json{}, request) == False{} : Bool}

law htmx_history_restore_requests_a_page:
  for request: Http.Request
  for history: {Some{"true"} == Http.header(request, "hx-history-restore-request") : Maybe<&2, String>}
  {Contract.html_fragment(Accept.Html{}, request) == False{} : Bool}
