import Base
import ../OpenApiCode/Access.bend as Access
import ./FormMode.bend as FormMode
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def Policy() -> Type:
  Result<&2, &2, String, Access.Mode>

# The component name is application-defined. Only the cookie understood by
# BWF's session store can establish an identity.
def cookie(requirement: Json.Json, +doc: Json.Json, optional: Bool) -> Policy:
  match requirement:
    case Json.Obj{(+name,Json.Arr{Nil{}}) <> Nil{}}:
      schemes = Doc.get(Doc.get(doc,"components"),"securitySchemes")
      +scheme = FormMode.resolved(Doc.get(schemes,name),doc)
      Lex.select(Policy(),String.eq(Doc.text(Doc.get(scheme,"type")),"apiKey") &&
        String.eq(Doc.text(Doc.get(scheme,"in")),"cookie") &&
        String.eq(Doc.text(Doc.get(scheme,"name")),"bwf_session"),
        _ => Done{Text.choose(Access.Mode,optional,Access.Visitor{},Access.SignedIn{})},
        _ => Fail{"unknown or unsupported security scheme " ++ name ++ " (expected apiKey in cookie bwf_session)"})
    case _: Fail{"expected one session security scheme with an empty array"}

# OpenAPI alternatives are OR, entries inside one requirement are AND.
# Never drop an unsupported requirement, even beside an anonymous alternative.
def requirements(value: Json.Json, doc: Json.Json) -> Policy:
  match value:
    case Json.Arr{Nil{}}: Done{Access.Public{}}
    case Json.Arr{Json.Obj{Nil{}} <> Nil{}}: Done{Access.Public{}}
    case Json.Arr{item <> Nil{}}: cookie(item,doc,False{})
    case Json.Arr{Json.Obj{Nil{}} <> item <> Nil{}}: cookie(item,doc,True{})
    case Json.Arr{item <> Json.Obj{Nil{}} <> Nil{}}: cookie(item,doc,True{})
    case _: Fail{"unsupported OpenAPI security requirements"}

def select(legacy: Maybe<&2,Json.Json>, spec: Json.Json, +doc: Json.Json) -> Policy:
  match legacy:
    case Some{_}: Fail{"x-bwf-access was removed. Use OpenAPI security and Controller.Context for anonymous sessions"}
    case None{}:
      global = Maybe.default(&2,Json.Json,Json.field(doc,"security"),Json.Arr{[]})
      requirements(Maybe.default(&2,Json.Json,Json.field(spec,"security"),global),doc)

def policy(+spec: Json.Json, +doc: Json.Json) -> Policy:
  select(Json.field(spec,"x-bwf-access"),spec,doc)

# Controller.Context requests server state on an anonymous endpoint.
# A form also needs a session for CSRF before a controller exists (bwf sync).
def context(policy: Access.Mode, kind: String, form: Bool) -> Access.Mode:
  match policy:
    case Access.Public{}: Text.choose(Access.Mode,form || String.eq(kind,"Controller.Context"),Access.Session{},Access.Public{})
    case other: other
