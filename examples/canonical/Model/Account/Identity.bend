import Base
import Bwf.Sql as Sql

def viewer(user: Maybe<&2, String>) -> Maybe<&2, Sql.Id<"users">>:
  match user:
    case None{}: None{}
    case Some{id}: Some{Sql.Id{id}}
