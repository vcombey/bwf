import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql
import Bwf.Form as Form
import Bwf.Text as Text
import Bwf.Html as Html
import Bwf.Accept as Accept
import ../Show.bend as Show
import ../../../View/Article.bsx as View

def comment_response(result: Sql.Outcome(Sql.Integer), live: Bool, slug: Api.ArticleSlug) -> Api.CommentResponse:
  match result live:
    case Fail{_} _: Api.Comment500{"Request failed"}
    case Done{Sql.Integer{"0"}} _: Api.Comment404{"Article or comment not found"}
    case Done{_} True{}: Api.Comment204{}
    case Done{_} False{}: Api.Comment303{Contract.To{Api.target_article(slug)}}

def rejected_page(response: Api.ArticlePageResponse<Accept.Html{}>) -> Api.CommentResponse:
  match response:
    case Api.ArticlePage200{body}: Api.Comment422{body}
    case Api.ArticlePage404{message}: Api.Comment404{message}
    case _: Api.Comment500{"Request failed"}

def rejected(fragment: Bool, user: Sql.Id<"users">, slug: Api.ArticleSlug, form: Html.Html) -> IO(Api.CommentResponse):
  match fragment:
    case True{}:
      do IO<Api.CommentResponse>:
        return Api.Comment422Fragment{form}
    case False{}:
      do IO<Api.CommentResponse>:
        page : Api.ArticlePageResponse<Accept.Html{}> <- Show.load_view(Some{user}, Accept.Html{}, Api.encode_ArticleSlug(slug), Some{form})
        return rejected_page(page)

def add_valid(valid: Bool, user: Sql.Id<"users">, live: Bool, +slug: Api.ArticleSlug, body: String, submitted: String) -> IO(Api.CommentResponse):
  match valid:
    case False{}:
      error = Api.error_CommentForm(Api.CommentFormFieldBody{}, "Write a comment of 1 to 20,000 characters")
      state = Form.attach_failure(~Api.CommentForm, error, Form.State{Api.CommentForm{submitted}, []})
      rejected(live, user, slug, Form.render(~Api.CommentForm, state, input => View.comment_submission(slug, input)))
    case True{}:
      address = Api.encode_ArticleSlug(slug)
      do IO<Api.CommentResponse>:
        result <- sql """
          INSERT INTO article_comments (article_id, author_id, body)
          SELECT id, ${user}, ${body} FROM articles WHERE slug = ${address}
        """
        return comment_response(result, live, slug)

def validate(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug, input: Api.CommentForm) -> IO(Api.CommentResponse):
  Controller.SignedIn{_, raw_user, _} = context
  Api.CommentForm{+body} = input
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +content = String.trim(body)
  add_valid(Nat.is_gt(String.length(content), 0n) && Nat.is_le(String.length(content), 20000n), user, live, slug, content, body)

def schema_error(context: Controller.SignedIn, fragment: Bool, +slug: Api.ArticleSlug, values: List<&2,Text.Field>, errors: List<&2,Form.FieldError<Api.CommentForm>>) -> IO(Api.CommentResponse):
  Controller.SignedIn{_,user,_} = context
  state : Form.State<Api.CommentForm> = Form.State{Api.CommentForm{Form.submitted(values,"body")},errors}
  rejected(fragment,Sql.Id{user},slug,Form.render(~Api.CommentForm,state,input => View.comment_submission(slug,input)))

def action(context: Controller.SignedIn, fragment: Bool, slug: Api.ArticleSlug, submission: Form.Submission<Api.CommentForm>) -> IO(Api.CommentResponse):
  match submission:
    case Form.Accepted{input}: validate(context,fragment,slug,input)
    case Form.Rejected{values,errors}: schema_error(context,fragment,slug,values,errors)
