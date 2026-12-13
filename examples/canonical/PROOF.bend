import Base
import ./Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Http.bend as Http
import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Url.bend as Url

import ./LAWS.bend as Laws
import ./routes/articles/post.bend as ArticleCreate

def and_false(left: Bool) -> {(left && False{}) == False{} : Bool}:
  match left:
    case True{}: {==}
    case False{}: {==}

def witness_agrees(valid: Bool, proof: Url.Proof(valid)) -> {Some{proof} == Url.witness(valid) : Maybe<&2, Url.Proof(valid)>}:
  match valid:
    case True{}:
      match proof:
        case Unit{}: {==}
    case False{}:
      match proof:

def Laws.whitespace_title_is_rejected(description, body, tags):
  {==}

def Laws.invalid_draft_cannot_publish(context, format, fragment, input, invalid):
  %invalid : {ArticleCreate.publish(_, input, context, format, fragment) == Laws.rejected_publication(format,fragment,input) : IO(GenApi.ArticlePublicationResponse<format>)}
  {==}

def Laws.blank_draft_field_is_rejected(value, maximum, blank):
  %blank : {(Bool.not(String.is_empty(_)) && Nat.is_le(String.length(value), maximum)) == False{} : Bool}
  {==}

def Laws.oversized_draft_field_is_rejected(value, maximum, oversized):
  %oversized : {(Bool.not(String.is_empty(String.trim(value))) && _) == False{} : Bool}
  and_false(Bool.not(String.is_empty(String.trim(value))))

def email_length(+email: String) -> Bool:
  Nat.is_ge(String.length(email), 1n) && Nat.is_le(String.length(email), 254n)

def Laws.email_requires_at_sign(email, missing_at):
  %missing_at : {(email_length(email) && _) == False{} : Bool}
  and_false(email_length(email))

def Laws.unchecked_password_cannot_register(name, email):
  {==}

def Laws.rejected_password_cannot_register(name, email, reason):
  {==}

def Laws.password_requires_eight_characters(password, too_short):
  %too_short : {(_ && Nat.is_le(String.length(password), 256n)) == False{} : Bool}
  {==}

def Laws.password_limits_length_to_256_characters(password, too_long):
  %too_long : {(Nat.is_ge(String.length(password), 8n) && _) == False{} : Bool}
  and_false(Nat.is_ge(String.length(password), 8n))

def Laws.article_new_is_reserved_on_plural_route():
  {==}

def Laws.article_slug_cannot_be_a_dot_segment():
  {==}

def Laws.slug_codec_round_trips(value, proof):
  %witness_agrees(GenApi.valid_ArticleSlug(value), proof) :
    {GenApi.checked_ArticleSlug(value, _) == Done{GenApi.ArticleSlug{value, proof}} : Result<&2, &2, String, GenApi.ArticleSlug>}
  {==}

def Laws.article_slug_encoding_is_injective(left, right, same):
  match left:
    case GenApi.ArticleSlug{a, _}:
      match right:
        case GenApi.ArticleSlug{b, _}: same

def Laws.article_link_agrees_with_route_encoder(slug):
  {==}

def Laws.escaped_article_link_round_trips(headers):
  {==}

def Laws.first_feed_page_has_no_previous_link(destination):
  {==}

def Laws.last_allowed_feed_page_has_no_next_link(destination):
  {==}

def Laws.absent_article_update_yields_not_found(slug):
  {==}

def Laws.article_update_redirects_to_saved_slug(slug):
  {==}

def Laws.zero_deleted_comments_yields_not_found(fragment, slug):
  match fragment:
    case True{}: {==}
    case False{}: {==}

def Laws.htmx_comment_delete_returns_no_content(slug):
  {==}

def Laws.json_is_never_an_htmx_fragment(request):
  {==}

def history_is_page(hx: Bool, boosted: Bool) -> {(hx && Bool.not(boosted || True{})) == False{} : Bool}:
  match boosted:
    case True{}: and_false(hx)
    case False{}: and_false(hx)

def Laws.htmx_history_restore_requests_a_page(request, history):
  +wire = request
  %history : {(String.eq(Text.value_or(Http.header(wire, "hx-request"), ""), "true") &&
    Bool.not((String.eq(Http.request_method(wire), "GET") && String.eq(Text.value_or(Http.header(wire, "hx-boosted"), ""), "true") &&
      String.is_empty(Text.value_or(Http.header(wire, "hx-target"), ""))) || String.eq(Text.value_or(_, ""), "true"))) == False{} : Bool}
  history_is_page(String.eq(Text.value_or(Http.header(wire, "hx-request"), ""), "true"),
    String.eq(Http.request_method(wire), "GET") && String.eq(Text.value_or(Http.header(wire, "hx-boosted"), ""), "true") &&
    String.is_empty(Text.value_or(Http.header(wire, "hx-target"), "")))
