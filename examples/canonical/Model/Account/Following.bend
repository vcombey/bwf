import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh

def same_user(left: Gen.UserId, right: Gen.UserId) -> Bool:
  match left right:
    case Sql.Id{a} Sql.Id{b}: String.eq(a, b)

def belongs_to_viewer(viewer: Maybe<&2, Gen.UserId>, follow: Gen.Follow) -> Bool:
  match viewer:
    case None{}: False{}
    case Some{user}: same_user(user, Gen.Follow.follower(follow))

def should_refresh(viewer: Maybe<&2, Gen.UserId>, follows: Gen.change_list(Gen.table.Follow{}),
  articles: Gen.change_list(Gen.table.Article{}), favorites: Gen.change_list(Gen.table.ArticleFavorite{}),
  users: Gen.change_list(Gen.table.User{})) -> Bool:
  match articles favorites users:
    case Nil{} Nil{} Nil{}: Gen.any_change(~Gen.table.Follow{}, ~Maybe<&2, Gen.UserId>, ~belongs_to_viewer, viewer, follows)
    case _ _ _: True{}

def refresh_filter(viewer: Maybe<&2, Gen.UserId>) -> Refresh.Filter:
  Gen.watch_lists([Gen.table.Follow{}, Gen.table.Article{}, Gen.table.ArticleFavorite{}, Gen.table.User{}], should_refresh(viewer))
