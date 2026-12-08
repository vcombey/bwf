import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import Bwf.Auth as Auth
import Bwf.Form as Form
import Bwf.Html as Html
import ../../../Model/Account/Validation.bend as Validation
import ../../../View/Account.bsx as AccountView

def registered(result: Sql.Outcome(Maybe<&2, Sql.Id<"users">>), context: Controller.Context) -> IO(Api.RegisterResponse):
  match result:
    case Fail{_}:
      do IO<Api.RegisterResponse>:
        return Api.Register500{"Request failed"}
    case Done{Some{Sql.Id{id}}}:
      do IO<Api.RegisterResponse>:
        return Api.Register303{Contract.SignIn{context, id, Api.target_home(None{}, None{}, None{})}}
    case Done{None{}}:
      do IO<Api.RegisterResponse>:
        return Api.Register409{"Username or email is already in use"}

def store_account(result: Result<&1, &1, U32 & String, String>, context: Controller.Context, username: String, email: String) -> IO(Api.RegisterResponse):
  match result:
    case Fail{_}:
      do IO<Api.RegisterResponse>:
        return Api.Register500{"Request failed"}
    case Done{hash}:
      do IO<Api.RegisterResponse>:
        row <- sql """
          INSERT INTO users (username, email, password_hash)
          VALUES (${username}, ${email}, ${hash})
          ON CONFLICT DO NOTHING RETURNING id
        """
        registered(row, context)

def rejected(fragment: Bool, form: Html.Html) -> Api.RegisterResponse:
  match fragment:
    case True{}: Api.Register422Fragment{form}
    case False{}: Api.Register422{AccountView.registration_page(form)}

def register_valid(state: Form.State<Api.Registration>, fragment: Bool, context: Controller.Context) -> IO(Api.RegisterResponse):
  match state:
    case Form.State{Api.Registration{username, email, password}, Nil{}}:
      do IO<Api.RegisterResponse>:
        hash : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        store_account(hash, context, String.trim(username), Validation.normalize_email(email))
    case invalid:
      do IO<Api.RegisterResponse>:
        return rejected(fragment, AccountView.registration_form(invalid))

def error_when(valid: Bool, field: Api.RegistrationField, message: String) -> List<&2, Form.FieldError<Api.Registration>>:
  Form.when_invalid(~Api.Registration, valid, Api.error_Registration(field, message))

def validate(context: Controller.Context, fragment: Bool, input: Api.Registration) -> IO(Api.RegisterResponse):
  Api.Registration{+name, +address, +password} = input
  errors = List.concat(&2, Form.FieldError<Api.Registration>, [
    error_when(Validation.valid_username(String.trim(name)), Api.RegistrationFieldUsername{}, "Enter a valid username"),
    error_when(Validation.valid_email(Validation.normalize_email(address)), Api.RegistrationFieldEmail{}, "Enter a valid email address"),
    error_when(Validation.valid_password(password), Api.RegistrationFieldPassword{}, "Use a password of 8 to 256 characters")])
  register_valid(Form.State{Api.Registration{name, address, password}, errors}, fragment, context)

def action(context: Controller.Context, fragment: Bool, submission: Form.Submission<Api.Registration>) -> IO(Api.RegisterResponse):
  match submission:
    case Form.Accepted{input}: validate(context,fragment,input)
    case Form.Rejected{+values,errors}:
      do IO<Api.RegisterResponse>:
        return rejected(fragment,AccountView.registration_form(Form.State{Api.Registration{Form.submitted(values,"username"),Form.submitted(values,"email"),""},errors}))
