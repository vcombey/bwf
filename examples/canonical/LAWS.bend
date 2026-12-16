import Base
import ./Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Route.bend as Route
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Url.bend as Url

import ./Model/Article/Draft.bend as Draft
import ./components/Feed.bend as Feed

# Article and account input

law whitespace_title_is_rejected:
  {Draft.title(GenApi.ArticleFormTitle{" \t\n", Unit{}})
    == IO.pure(Result<&2, &2, Draft.Blank, GenApi.ArticleFormTitle>, Fail{Draft.Blank{}})
    : IO(Result<&2, &2, Draft.Blank, GenApi.ArticleFormTitle>)}

law invalid_draft_cannot_publish:
  for context: Controller.SignedIn
  for draft: Maybe<&2, GenApi.ArticleForm>
  for issues: List<&2, Form.Issue<GenApi.ArticleFormField, Draft.BusinessError>>
  for present: List<&2, Form.Issue<GenApi.ArticleFormField, Draft.BusinessError>> -> Form.Output
  for action: Controller.SignedIn -> GenApi.ArticleForm -> IO(GenApi.CreateArticleResult(Draft.BusinessError))
  {Form.finish_step(Controller.SignedIn, GenApi.ArticleFormField, GenApi.ArticlePublicationResponse,
    Draft.BusinessError, GenApi.ArticleForm, Form.Submit{}, context, None{}, Form.Step{draft, issues}, present, action)
    == IO.pure(Form.Decision<GenApi.ArticlePublicationResponse>, Form.FeedbackResponse{False{}, present(issues)})
    : IO(Form.Decision<GenApi.ArticlePublicationResponse>)}

law blank_draft_field_is_rejected:
  for value: GenApi.ArticleFormBody
  for blank: {"" == String.trim(GenApi.encode_ArticleFormBody(value)) : String}
  {Draft.body(value) == IO.pure(Result<&2, &2, Draft.Blank, GenApi.ArticleFormBody>, Fail{Draft.Blank{}})
    : IO(Result<&2, &2, Draft.Blank, GenApi.ArticleFormBody>)}

law oversized_draft_field_is_rejected:
  for value: String
  for oversized: {False{} == Nat.is_le(String.length(value), 200n) : Bool}
  {GenApi.valid_ArticleFormTitle(value) == False{} : Bool}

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

# Exercise the generated UPDATE ... RETURNING handler with a known SQL result.
def update_response(slug: GenApi.ArticleSlug, row: Maybe<&2, String>) -> IO(GenApi.ArticleEditResponse):
  -R = GenApi.ArticleEditResponse
  Action.run(R, do Action.Task<R, R>:
    _ : String <- GenApi.require_ArticleEdit(String, IO.pure(Sql.Outcome(Maybe<&2, String>), Done{row}))
    return GenApi.ArticleEdit303{Contract.To{GenApi.target_article(slug)}})

law absent_article_update_yields_not_found:
  for slug: GenApi.ArticleSlug
  {update_response(slug, None{})
    == IO.pure(GenApi.ArticleEditResponse, GenApi.ArticleEdit404{}) : IO(GenApi.ArticleEditResponse)}

law article_update_redirects_to_saved_slug:
  for slug: GenApi.ArticleSlug
  {update_response(slug, Some{GenApi.encode_ArticleSlug(slug)})
    == IO.pure(GenApi.ArticleEditResponse, GenApi.ArticleEdit303{Contract.To{GenApi.ToArticle{slug}}}) : IO(GenApi.ArticleEditResponse)}

def deleted_comment(row: Maybe<&2, Sql.Integer>) -> IO(GenApi.DeleteCommentResponse):
  -R = GenApi.DeleteCommentResponse
  Action.run(R, do Action.Task<R, R>:
    _ : Sql.Integer <- GenApi.require_DeleteComment(Sql.Integer, IO.pure(Sql.Outcome(Maybe<&2, Sql.Integer>), Done{row}))
    return GenApi.DeleteComment204{})

law zero_deleted_comments_yields_not_found:
  {deleted_comment(None{})
    == IO.pure(GenApi.DeleteCommentResponse, GenApi.DeleteComment404{}) : IO(GenApi.DeleteCommentResponse)}

law comment_delete_returns_no_content:
  for id: Sql.Integer
  {deleted_comment(Some{id})
    == IO.pure(GenApi.DeleteCommentResponse, GenApi.DeleteComment204{}) : IO(GenApi.DeleteCommentResponse)}

law json_is_never_an_htmx_fragment:
  for request: Http.Request
  {Contract.html_fragment(Accept.Json{}, request) == False{} : Bool}

law htmx_history_restore_requests_a_page:
  for request: Http.Request
  for history: {Some{"true"} == Http.header(request, "hx-history-restore-request") : Maybe<&2, String>}
  {Contract.html_fragment(Accept.Html{}, request) == False{} : Bool}
