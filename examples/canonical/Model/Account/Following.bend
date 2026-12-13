import Base
import ../../Gen/Db.bend as GenDb

import bend-web-framework@0.1.0.0/Sql.bend as Sql
import bend-web-framework@0.1.0.0/RefreshPolicy.bend as Refresh

def same_user(left: Sql.Id<"users">, right: Sql.Id<"users">) -> Bool:
  match left right:
    case Sql.Id{a} Sql.Id{b}: String.eq(a, b)

def belongs_to_viewer(viewer: Maybe<&2, Sql.Id<"users">>, follow: GenDb.Follow) -> Bool:
  match viewer:
    case None{}: False{}
    case Some{user}: same_user(user, GenDb.Follow.follower(follow))

def should_refresh(viewer: Maybe<&2, Sql.Id<"users">>, follows: GenDb.change_list(GenDb.table.Follow{}),
                   articles: GenDb.change_list(GenDb.table.Article{}), favorites: GenDb.change_list(GenDb.table.ArticleFavorite{}),
                   users: GenDb.change_list(GenDb.table.User{})) -> Bool:
  match articles favorites users:
    case Nil{} Nil{} Nil{}: GenDb.any_change(~GenDb.table.Follow{}, ~Maybe<&2, Sql.Id<"users">>, ~belongs_to_viewer, viewer, follows)
    case _ _ _: True{}

def refresh_filter(viewer: Maybe<&2, Sql.Id<"users">>) -> Refresh.Filter:
  GenDb.watch_lists([GenDb.table.Follow{}, GenDb.table.Article{}, GenDb.table.ArticleFavorite{}, GenDb.table.User{}], should_refresh(viewer))
