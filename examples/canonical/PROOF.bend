import Base
import ./Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Url.bend as Url

import ./LAWS.bend as Laws
import ./Model/Article/Draft.bend as Draft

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

def Laws.whitespace_title_is_rejected():
  {==}

def Laws.invalid_draft_cannot_publish(format, context, draft, issues, present, action):
  {==}

def Laws.blank_draft_field_is_rejected(value, blank):
  %blank : {IO.pure(Result<&2, &2, Draft.Blank, Gen.ArticleFormBody>,
    Text.choose(Result<&2, &2, Draft.Blank, Gen.ArticleFormBody>, String.is_empty(_), Fail{Draft.Blank{}}, Done{value}))
    == IO.pure(Result<&2, &2, Draft.Blank, Gen.ArticleFormBody>, Fail{Draft.Blank{}})
    : IO(Result<&2, &2, Draft.Blank, Gen.ArticleFormBody>)}
  {==}

def non_space(value: String) -> Bool:
  Bool.not(String.is_empty(String.join(String.split(value, ' '), "")))

def failed_length_check(left: Bool, right: Bool) -> {((left && False{}) && right) == False{} : Bool}:
  match left:
    case True{}: {==}
    case False{}: {==}

def oversized_title(+value: String) -> {((Nat.is_ge(String.length(value), 1n) && False{}) && non_space(value)) == False{} : Bool}:
  failed_length_check(Nat.is_ge(String.length(value), 1n), non_space(value))

def Laws.oversized_draft_field_is_rejected(value, oversized):
  %oversized : {((Nat.is_ge(String.length(value), 1n) && _) && non_space(value)) == False{} : Bool}
  oversized_title(value)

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

def Laws.article_slug_cannot_be_a_dot_segment():
  {==}

def Laws.slug_codec_round_trips(value, proof):
  %witness_agrees(Gen.valid_ArticleSlug(value), proof) :
    {Gen.checked_ArticleSlug(value, _) == Done{Gen.ArticleSlug{value, proof}} : Result<&2, &2, String, Gen.ArticleSlug>}
  {==}

def Laws.article_slug_encoding_is_injective(left, right, same):
  match left:
    case Gen.ArticleSlug{a, _}:
      match right:
        case Gen.ArticleSlug{b, _}: same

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

def Laws.zero_deleted_comments_yields_not_found():
  {==}

def Laws.comment_delete_returns_no_content(id):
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
