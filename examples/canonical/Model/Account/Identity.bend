import Base
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

def user_id(context: Controller.SignedIn) -> Sql.Id<"users">:
  Sql.Id{Controller.signed_in_user(context)}

def viewer(user: Maybe<&2, String>) -> Maybe<&2, Sql.Id<"users">>:
  match user:
    case None{}: None{}
    case Some{id}: Some{Sql.Id{id}}
