import Base
import Bwf.Db as Db
import Bwf.Sql as Sql
import Bwf.RefreshPolicy as Refresh

def same_user(left: Sql.Id<"users">, right: Sql.Id<"users">) -> Bool:
  match left right:
    case Sql.Id{a} Sql.Id{b}: String.eq(a, b)

def belongs_to_viewer(viewer: Maybe<&2, Sql.Id<"users">>, follow: Db.Follow) -> Bool:
  match viewer:
    case None{}: False{}
    case Some{user}: same_user(user, Db.Follow.follower(follow))

def should_refresh(viewer: Maybe<&2, Sql.Id<"users">>, follows: Db.change_list(Db.table.Follow{}),
                   articles: Db.change_list(Db.table.Article{}), favorites: Db.change_list(Db.table.ArticleFavorite{}),
                   users: Db.change_list(Db.table.User{})) -> Bool:
  match articles favorites users:
    case Nil{} Nil{} Nil{}: Db.any_change(~Db.table.Follow{}, ~Maybe<&2, Sql.Id<"users">>, ~belongs_to_viewer, viewer, follows)
    case _ _ _: True{}

def refresh_filter(viewer: Maybe<&2, Sql.Id<"users">>) -> Refresh.Filter:
  Db.watch_lists([Db.table.Follow{}, Db.table.Article{}, Db.table.ArticleFavorite{}, Db.table.User{}], should_refresh(viewer))
