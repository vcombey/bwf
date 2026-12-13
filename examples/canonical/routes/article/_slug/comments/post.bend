import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Sql.bend as Sql
import bend-web-framework@0.1.0.0/Form.bend as Form
import bend-web-framework@0.1.0.0/Text.bend as Text
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Accept.bend as Accept

import ../get.bend as Show

def comment_response(result: Sql.Outcome(Sql.Integer), live: Bool, slug: GenApi.ArticleSlug) -> GenApi.CommentResponse:
  match result live:
    case Fail{_} _: GenApi.Comment500{"Request failed"}
    case Done{Sql.Integer{"0"}} _: GenApi.Comment404{"Article or comment not found"}
    case Done{_} True{}: GenApi.Comment204{}
    case Done{_} False{}: GenApi.Comment303{Contract.To{GenApi.target_article(slug)}}

def rejected_page(response: GenApi.ArticlePageResponse<Accept.Html{}>) -> GenApi.CommentResponse:
  match response:
    case GenApi.ArticlePage200{body}: GenApi.Comment422{body}
    case GenApi.ArticlePage404{message}: GenApi.Comment404{message}
    case _: GenApi.Comment500{"Request failed"}

def rejected(fragment: Bool, user: Sql.Id<"users">, slug: GenApi.ArticleSlug, form: Html.Html) -> IO(GenApi.CommentResponse):
  match fragment:
    case True{}:
      do IO<GenApi.CommentResponse>:
        return GenApi.Comment422Fragment{form}
    case False{}:
      do IO<GenApi.CommentResponse>:
        page : GenApi.ArticlePageResponse<Accept.Html{}> <- Show.load_view(Some{user}, Accept.Html{}, GenApi.encode_ArticleSlug(slug), Some{form})
        return rejected_page(page)

def add_valid(valid: Bool, user: Sql.Id<"users">, live: Bool, +slug: GenApi.ArticleSlug, body: String, submitted: String) -> IO(GenApi.CommentResponse):
  match valid:
    case False{}:
      error = GenApi.error_CommentForm(GenApi.CommentFormFieldBody{}, "Write a comment of 1 to 20,000 characters")
      state = Form.attach_failure(~GenApi.CommentForm, error, Form.State{GenApi.CommentForm{submitted}, []})
      rejected(live, user, slug, Form.render(~GenApi.CommentForm, state, input => Show.comment_submission(slug, input)))
    case True{}:
      address = GenApi.encode_ArticleSlug(slug)
      do IO<GenApi.CommentResponse>:
        result <- sql """
          INSERT INTO article_comments (article_id, author_id, body)
          SELECT id, ${user}, ${body} FROM articles WHERE slug = ${address}
        """
        return comment_response(result, live, slug)

def validate(context: Controller.SignedIn, live: Bool, slug: GenApi.ArticleSlug, input: GenApi.CommentForm) -> IO(GenApi.CommentResponse):
  Controller.SignedIn{_, raw_user, _} = context
  GenApi.CommentForm{+body} = input
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +content = String.trim(body)
  add_valid(Nat.is_gt(String.length(content), 0n) && Nat.is_le(String.length(content), 20000n), user, live, slug, content, body)

def schema_error(context: Controller.SignedIn, fragment: Bool, +slug: GenApi.ArticleSlug, values: List<&2,Text.Field>, errors: List<&2,Form.FieldError<GenApi.CommentForm>>) -> IO(GenApi.CommentResponse):
  Controller.SignedIn{_,user,_} = context
  state : Form.State<GenApi.CommentForm> = Form.State{GenApi.CommentForm{Form.submitted(values,"body")},errors}
  rejected(fragment,Sql.Id{user},slug,Form.render(~GenApi.CommentForm,state,input => Show.comment_submission(slug,input)))

def action(context: Controller.SignedIn, fragment: Bool, slug: GenApi.ArticleSlug, submission: Form.Submission<GenApi.CommentForm>) -> IO(GenApi.CommentResponse):
  match submission:
    case Form.Accepted{input}: validate(context,fragment,slug,input)
    case Form.Rejected{values,errors}: schema_error(context,fragment,slug,values,errors)
