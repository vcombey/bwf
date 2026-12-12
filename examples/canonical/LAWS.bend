import Base
import ./openapi.yaml as Api
import ./Model/Account/Validation.bend as Account
import ./Model/Article/Draft.bend as Draft
import ./routes/articles/post.bend as ArticleCreate
import ./routes/article/_slug/comments/_comment/delete.bend as CommentRemove
import ./routes/editor/_slug/post.bend as ArticleUpdate
import ./routes/Feed.bend as Feed
import Bwf.Accept as Accept
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Html as Html
import Bwf.Form as Form
import Bwf.Http as Http
import Bwf.Route as Route
import Bwf.Sql as Sql
import Bwf.Text as Text
import Bwf.Url as Url

# Article and account input

law whitespace_title_is_rejected:
  for description: String
  for body: String
  for tags: Maybe<&2, String>
  {Draft.prepare(Api.ArticleForm{Api.ArticleFormTitle{" \t\n",Unit{}}, description, body, tags}) == None{} : Maybe<&2, Api.ArticleForm>}

def rejected_publication(format: Accept.Representation, fragment: Bool, +input: Api.ArticleForm) -> IO(Api.ArticlePublicationResponse<format>):
  do IO<Api.ArticlePublicationResponse<format>>:
    return ArticleCreate.rejected(format,fragment,Draft.fields(input),Draft.errors(input))

law invalid_draft_cannot_publish:
  for context: Controller.SignedIn
  for format: Accept.Representation
  for fragment: Bool
  for input: Api.ArticleForm
  for invalid: {None{} == Draft.prepare(input) : Maybe<&2, Api.ArticleForm>}
  {ArticleCreate.action(context, format, fragment, Form.Accepted{input})
    == rejected_publication(format, fragment, input) : IO(Api.ArticlePublicationResponse<format>)}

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
  {Account.valid_email(email) == False{} : Bool}

law password_requires_eight_characters:
  for password: String
  for too_short: {False{} == Nat.is_ge(String.length(password), 8n) : Bool}
  {Account.valid_password(password) == False{} : Bool}

law password_limits_length_to_256_characters:
  for password: String
  for too_long: {False{} == Nat.is_le(String.length(password), 256n) : Bool}
  {Account.valid_password(password) == False{} : Bool}

# Generated routes and feed navigation

law article_new_is_reserved_on_plural_route:
  {Api.valid_ArticleAddress("new") == False{} : Bool}

law article_slug_cannot_be_a_dot_segment:
  {(Api.valid_ArticleSlug(".") || Api.valid_ArticleSlug("..")) == False{} : Bool}

law slug_codec_round_trips:
  for value: String
  for proof: Url.Proof(Api.valid_ArticleSlug(value))
  {Api.decode_ArticleSlug(Api.encode_ArticleSlug(Api.ArticleSlug{value, proof}))
    == Done{Api.ArticleSlug{value, proof}} : Result<&2, &2, String, Api.ArticleSlug>}

def slug_text(slug: Api.ArticleSlug) -> String:
  Api.ArticleSlug{value, _} = slug
  value

law article_slug_encoding_is_injective:
  for left: Api.ArticleSlug
  for right: Api.ArticleSlug
  for same: {Api.encode_ArticleSlug(left) == Api.encode_ArticleSlug(right) : String}
  {slug_text(left) == slug_text(right) : String}

law article_link_agrees_with_route_encoder:
  for slug: Api.ArticleSlug
  {Route.path_to(Api.ArticlePath, Api.route_article(), Api.ArticlePath{slug})
    == Done{Api.path_article(slug)} : Result<&2, &2, String, String>}

def escaped_slug() -> Api.ArticleSlug:
  Api.ArticleSlug{"café / +?%", Unit{}}

law escaped_article_link_round_trips:
  for headers: List<&2, Text.Field>
  {Route.match_path(Api.ArticlePath, Api.route_article(), Http.Request{"GET", Api.path_article(escaped_slug()), [], headers, ""})
    == Done{Api.ArticlePath{escaped_slug()}} : Result<&2, &2, String, Api.ArticlePath>}

law first_feed_page_has_no_previous_link:
  for destination: Api.Destination
  {Feed.previous(destination, 0) == Html.Fragment{[]} : Html.Html}

law last_allowed_feed_page_has_no_next_link:
  for destination: Api.Destination
  {Feed.next(destination, 99999, True{}) == Html.Fragment{[]} : Html.Html}

# Response decisions, given the result reported by the database

law absent_article_update_yields_not_found:
  for slug: Api.ArticleSlug
  {ArticleUpdate.article_saved(slug, None{}) == Api.ArticleEdit404{"Article not found or not owned by you"} : Api.ArticleEditResponse}

law article_update_redirects_to_saved_slug:
  for slug: Api.ArticleSlug
  {ArticleUpdate.article_saved(slug, Some{Api.encode_ArticleSlug(slug)})
    == Api.ArticleEdit303{Contract.To{Api.ToArticle{slug}}} : Api.ArticleEditResponse}

law zero_deleted_comments_yields_not_found:
  for fragment: Bool
  for slug: Api.ArticleSlug
  {CommentRemove.comment_response(Done{Sql.Integer{"0"}}, fragment, slug)
    == Api.Comment404{"Article or comment not found"} : Api.CommentResponse}

law htmx_comment_delete_returns_no_content:
  for slug: Api.ArticleSlug
  {CommentRemove.comment_response(Done{Sql.Integer{"1"}}, True{}, slug) == Api.Comment204{} : Api.CommentResponse}

law json_is_never_an_htmx_fragment:
  for request: Http.Request
  {Contract.html_fragment(Accept.Json{}, request) == False{} : Bool}

law htmx_history_restore_requests_a_page:
  for request: Http.Request
  for history: {Some{"true"} == Http.header(request, "hx-history-restore-request") : Maybe<&2, String>}
  {Contract.html_fragment(Accept.Html{}, request) == False{} : Bool}
