import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Sql.bend as Sql

def same_user(left: Gen.UserId, right: Gen.UserId) -> Bool:
  match left right:
    case Sql.Id{a, _} Sql.Id{b, _}: String.eq(a, b)

def belongs_to_viewer(viewer: Maybe<&2, Gen.UserId>, follow: Gen.Follow) -> Bool:
  match viewer:
    case None{}: False{}
    case Some{user}: same_user(user, Gen.Follow.follower(follow))
