import Base
import ./Gen/Types.bend as Gen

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
  {Draft.title(Gen.ArticleFormTitle{" \t\n", Unit{}})
    == IO.pure(Result<&2, &2, Draft.Blank, Gen.ArticleFormTitle>, Fail{Draft.Blank{}})
    : IO(Result<&2, &2, Draft.Blank, Gen.ArticleFormTitle>)}

law invalid_draft_cannot_publish:
  for format: Accept.Representation
  for context: Controller.SignedIn
  for draft: Maybe<&2, Gen.ArticleForm>
  for issues: List<&2, Form.Issue<Gen.ArticleFormField, Draft.BusinessError>>
  for present: List<&2, Form.Issue<Gen.ArticleFormField, Draft.BusinessError>> -> Form.Output
  for action: Controller.SignedIn -> Gen.ArticleForm -> IO(Gen.CreateArticleResult(Draft.BusinessError, format))
  {Form.finish_step(Controller.SignedIn, Gen.ArticleFormField, Gen.CreateArticleResponse<format>,
    Draft.BusinessError, Gen.ArticleForm, Form.Submit{}, context, None{}, Form.Step{draft, issues}, present, action)
    == IO.pure(Form.Decision<Gen.CreateArticleResponse<format>>, Form.FeedbackResponse{False{}, present(issues)})
    : IO(Form.Decision<Gen.CreateArticleResponse<format>>)}

law blank_draft_field_is_rejected:
  for value: Gen.ArticleFormBody
  for blank: {"" == String.trim(Gen.encode_ArticleFormBody(value)) : String}
  {Draft.body(value) == IO.pure(Result<&2, &2, Draft.Blank, Gen.ArticleFormBody>, Fail{Draft.Blank{}})
    : IO(Result<&2, &2, Draft.Blank, Gen.ArticleFormBody>)}

law oversized_draft_field_is_rejected:
  for value: String
  for oversized: {False{} == Nat.is_le(String.length(value), 200n) : Bool}
  {Gen.valid_ArticleFormTitle(value) == False{} : Bool}

law email_requires_at_sign:
  for email: String
  for missing_at: {False{} == String.contains(email, "@") : Bool}
  {Gen.valid_Email(email) == False{} : Bool}

law unchecked_password_cannot_register:
  for name: Gen.AccountUsername
  for email: Gen.Email
  {Gen.assemble_Register(Gen.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Unchecked{}})
    == None{} : Maybe<&2, Gen.Registration>}

law rejected_password_cannot_register:
  for name: Gen.AccountUsername
  for email: Gen.Email
  for reason: Form.Problem<Gen.NewPasswordError>
  {Gen.assemble_Register(Gen.RegisterInput{Form.Valid{name}, Form.Valid{email}, Form.Invalid{reason}})
    == None{} : Maybe<&2, Gen.Registration>}

law password_requires_eight_characters:
  for password: String
  for too_short: {False{} == Nat.is_ge(String.length(password), 8n) : Bool}
  {Gen.valid_NewPassword(password) == False{} : Bool}

law password_limits_length_to_256_characters:
  for password: String
  for too_long: {False{} == Nat.is_le(String.length(password), 256n) : Bool}
  {Gen.valid_NewPassword(password) == False{} : Bool}

# Generated routes and feed navigation

law article_slug_cannot_be_a_dot_segment:
  {(Gen.valid_ArticleSlug(".") || Gen.valid_ArticleSlug("..")) == False{} : Bool}

law slug_codec_round_trips:
  for value: String
  for proof: Url.Proof(Gen.valid_ArticleSlug(value))
  {Gen.decode_ArticleSlug(Gen.encode_ArticleSlug(Gen.ArticleSlug{value, proof}))
    == Done{Gen.ArticleSlug{value, proof}} : Result<&2, &2, String, Gen.ArticleSlug>}

def slug_text(slug: Gen.ArticleSlug) -> String:
  Gen.ArticleSlug{value, _} = slug
  value

law article_slug_encoding_is_injective:
  for left: Gen.ArticleSlug
  for right: Gen.ArticleSlug
  for same: {Gen.encode_ArticleSlug(left) == Gen.encode_ArticleSlug(right) : String}
  {slug_text(left) == slug_text(right) : String}

def article_url(slug: Gen.ArticleSlug) -> String:
  url("/article/{slug}")

law article_link_agrees_with_route_encoder:
  for slug: Gen.ArticleSlug
  {Route.path_to(Gen.ArticlePath, Gen.route_article(), Gen.ArticlePath{slug})
    == Done{article_url(slug)} : Result<&2, &2, String, String>}

def escaped_slug() -> Gen.ArticleSlug:
  Gen.ArticleSlug{"café / +?%", Unit{}}

law escaped_article_link_round_trips:
  for headers: List<&2, Text.Field>
  {Route.match_path(Gen.ArticlePath, Gen.route_article(), Http.Request{"GET", article_url(escaped_slug()), [], headers, ""})
    == Done{Gen.ArticlePath{escaped_slug()}} : Result<&2, &2, String, Gen.ArticlePath>}

law first_feed_page_has_no_previous_link:
  for source: Feed.Source
  {Feed.previous(source, 0) == Html.Fragment{[]} : Html.Html}

law last_allowed_feed_page_has_no_next_link:
  for source: Feed.Source
  {Feed.next(source, 99999, True{}) == Html.Fragment{[]} : Html.Html}

# Response decisions, given the result reported by the database

# Exercise the generated UPDATE ... RETURNING handler with a known SQL result.
def update_response(slug: Gen.ArticleSlug, row: Maybe<&2, String>) -> IO(Gen.UpdateArticleResponse):
  -R = Gen.UpdateArticleResponse
  Action.run(R, do Action.Task<R, R>:
    _ : String <- Gen.require_UpdateArticle(String, IO.pure(Sql.Outcome(Maybe<&2, String>), Done{row}))
    return Gen.UpdateArticle303{Contract.To{url("/article/{slug}")}})

law absent_article_update_yields_not_found:
  for slug: Gen.ArticleSlug
  {update_response(slug, None{})
    == IO.pure(Gen.UpdateArticleResponse, Gen.UpdateArticle404{}) : IO(Gen.UpdateArticleResponse)}

law article_update_redirects_to_saved_slug:
  for slug: Gen.ArticleSlug
  {update_response(slug, Some{Gen.encode_ArticleSlug(slug)})
    == IO.pure(Gen.UpdateArticleResponse, Gen.UpdateArticle303{Contract.To{url("/article/{slug}")}}) : IO(Gen.UpdateArticleResponse)}

def deleted_comment(row: Maybe<&2, Sql.Integer>) -> IO(Gen.DeleteCommentResponse):
  -R = Gen.DeleteCommentResponse
  Action.run(R, do Action.Task<R, R>:
    _ : Sql.Integer <- Gen.require_DeleteComment(Sql.Integer, IO.pure(Sql.Outcome(Maybe<&2, Sql.Integer>), Done{row}))
    return Gen.DeleteComment204{})

law zero_deleted_comments_yields_not_found:
  {deleted_comment(None{})
    == IO.pure(Gen.DeleteCommentResponse, Gen.DeleteComment404{}) : IO(Gen.DeleteCommentResponse)}

law comment_delete_returns_no_content:
  for id: Sql.Integer
  {deleted_comment(Some{id})
    == IO.pure(Gen.DeleteCommentResponse, Gen.DeleteComment204{}) : IO(Gen.DeleteCommentResponse)}

law json_is_never_an_htmx_fragment:
  for request: Http.Request
  {Contract.html_fragment(Accept.Json{}, request) == False{} : Bool}

law htmx_history_restore_requests_a_page:
  for request: Http.Request
  for history: {Some{"true"} == Http.header(request, "hx-history-restore-request") : Maybe<&2, String>}
  {Contract.html_fragment(Accept.Html{}, request) == False{} : Bool}
