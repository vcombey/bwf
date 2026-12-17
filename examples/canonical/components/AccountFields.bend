import Base
import ../Gen/Types.bend as Gen
import ../Gen/Messages.bend as GenMessages
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

def username(problem: Form.Problem<Gen.AccountUsernameError>) -> GenMessages.Message:
  match problem:
    case Form.Missing{}: GenMessages.RequiredField{}
    case Form.Duplicate{}: GenMessages.DuplicateField{}
    case Form.Malformed{}: GenMessages.UsernameInvalid{}
    case Form.Constraint{Gen.AccountUsernameMalformed{}}: GenMessages.UsernameInvalid{}
    case Form.Constraint{Gen.AccountUsernameTooShort{n}}: GenMessages.TooShort{n}
    case Form.Constraint{Gen.AccountUsernameTooLong{n}}: GenMessages.TooLong{n}

def email(problem: Form.Problem<Gen.EmailError>) -> GenMessages.Message:
  match problem:
    case Form.Missing{}: GenMessages.RequiredField{}
    case Form.Duplicate{}: GenMessages.DuplicateField{}
    case Form.Malformed{}: GenMessages.EmailInvalid{}
    case Form.Constraint{Gen.EmailMalformed{}}: GenMessages.EmailInvalid{}
    case Form.Constraint{Gen.EmailTooShort{n}}: GenMessages.TooShort{n}
    case Form.Constraint{Gen.EmailTooLong{n}}: GenMessages.TooLong{n}

def new_password(error: Form.Reason<Gen.NewPasswordError, Empty>) -> GenMessages.Message:
  match error:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.NewPasswordTooShort{n}}}: GenMessages.TooShort{n}
    case Form.Broken{Form.Constraint{Gen.NewPasswordTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{never}: Empty.absurd(GenMessages.Message, never)

def feedback(~X: Data, ~E: Data, ~message: Form.Reason<X, E> -> GenMessages.Message,
  locale: GenMessages.Locale, +name: String, status: Form.Status<X, E>) -> Html.Html:
  match status:
    case Form.Failed{reason}:
      <ui-field-error id={"error-" ++ name} data-slot="field-error" data-bwf-error-for={name} match="true" role="alert">
        {GenMessages.translate(locale, message(reason))}
      </ui-field-error>
    case _: <></>

def field(~X: Data, ~E: Data, ~message: Form.Reason<X, E> -> GenMessages.Message,
  locale: GenMessages.Locale, name: String, input: Form.Field<X, E>) -> Html.Html:
  feedback(~X, ~E, ~message, locale, name, Form.status(~X, ~E, input))
