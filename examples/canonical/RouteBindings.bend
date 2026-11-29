import Base
import ./openapi.yaml as Api
import ./messages.mf2.json as Messages
import Bwf.Http as Http
import Bwf.I18n as I18n
import Bwf.Text as Text
import Bwf.Controller as Controller
import Bwf.Router as Router
import ./View/Errors.bsx as Errors
import ./Controller/Account/Login/Show.bend as LoginShow
import ./Controller/Account/Login/Submit.bend as LoginSubmit
import ./Controller/Account/Logout.bend as AccountLogout
import ./Controller/Account/Register/Show.bend as RegisterShow
import ./Controller/Account/Register/Submit.bend as RegisterSubmit
import ./Controller/Account/Settings/Save.bend as SettingsSave
import ./Controller/Account/Settings/Show.bend as SettingsShow
import ./Controller/Articles/Aliases/Delete.bend as ArticleAliasDelete
import ./Controller/Articles/Aliases/Show.bend as ArticleAliasShow
import ./Controller/Articles/Comments/Add.bend as CommentAdd
import ./Controller/Articles/Comments/Remove.bend as CommentRemove
import ./Controller/Articles/Create.bend as ArticleCreate
import ./Controller/Articles/Delete.bend as ArticleDelete
import ./Controller/Articles/Editor/Edit.bend as EditorEdit
import ./Controller/Articles/Editor/New.bend as EditorNew
import ./Controller/Articles/Editor/Show.bend as EditorShow
import ./Controller/Articles/Favorites/Add.bend as FavoriteAdd
import ./Controller/Articles/Favorites/Remove.bend as FavoriteRemove
import ./Controller/Articles/Index.bend as ArticleIndex
import ./Controller/Articles/Show.bend as ArticleShow
import ./Controller/Articles/Update.bend as ArticleUpdate
import ./Controller/Docs/Swagger.bend as Swagger
import ./Controller/Health/Check.bend as HealthCheck
import ./Controller/Profiles/Favorites.bend as ProfileFavorites
import ./Controller/Profiles/Following/Follow.bend as Follow
import ./Controller/Profiles/Following/Unfollow.bend as Unfollow
import ./Controller/Profiles/Show.bend as ProfileShow
import ./View/Layout.bsx as Layout

def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnHome{}: ArticleIndex.action
    case Api.OnHealth{}: HealthCheck.action
    case Api.OnSwagger{}: context => Swagger.action()
    case Api.OnEditor{}: EditorShow.action
    case Api.OnNewArticle{}: EditorNew.action
    case Api.OnSettings{}: SettingsShow.action
    case Api.OnAccount{}: LoginShow.action
    case Api.OnRegisterPage{}: RegisterShow.action
    case Api.OnArticle{}: ArticleShow.action
    case Api.OnArticleAlias{}: ArticleAliasShow.action
    case Api.OnEditArticle{}: EditorEdit.action
    case Api.OnProfile{}: ProfileShow.action
    case Api.OnProfileFavorites{}: ProfileFavorites.action
    case Api.OnLogin{}: LoginSubmit.action
    case Api.OnRegister{}: RegisterSubmit.action
    case Api.OnLogout{}: AccountLogout.action
    case Api.OnSaveSettings{}: SettingsSave.action
    case Api.OnCreateArticle{}: ArticleCreate.action
    case Api.OnUpdateArticle{}: ArticleUpdate.action
    case Api.OnDeleteArticle{}: ArticleDelete.action
    case Api.OnDeleteArticleAlias{}: ArticleAliasDelete.action
    case Api.OnFavorite{}: FavoriteAdd.action
    case Api.OnUnfavorite{}: FavoriteRemove.action
    case Api.OnComment{}: CommentAdd.action
    case Api.OnDeleteComment{}: CommentRemove.action
    case Api.OnFollow{}: Follow.action
    case Api.OnUnfollow{}: Unfollow.action

def watch(op: Api.Operation) -> Api.Watch(op):
  match op:
    case Api.OnHome{}: ArticleIndex.watch
    case Api.OnArticle{}: ArticleShow.watch
    case Api.OnArticleAlias{}: ArticleAliasShow.watch
    case Api.OnProfile{}: ProfileShow.watch
    case Api.OnProfileFavorites{}: ProfileFavorites.watch
    case other: Api.without_watch(other)

def localized(response: Http.Response) -> Http.Response:
  Http.Response{status, +headers, body} = response
  +kind = Text.value_or(Text.lookup(headers, "Content-Type"), "")
  Http.Response{status, Text.choose(List<&2, Text.Field>, String.starts_with(kind, "text/html"),
    Controller.response_header(Text.Field{"Vary", "Accept-Language"}, headers), headers), body}

def localized_app(config: Controller.Config, +request: Http.Request) -> IO(Http.Response):
  +language = Text.value_or(Http.header(request, "Accept-Language"), "")
  +locale = I18n.preferred(~Messages.Locale, ~Messages.locale_from_code, Messages.default_locale(), language)
  do IO<Http.Response>:
    response : Http.Response <- Router.dispatch_with_layout(body => Layout.default_layout(locale, body),
      Errors.views(), Api.mount_with_refresh(~handler, ~watch), config, request)
    return localized(response)

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  localized_app(config, request)
