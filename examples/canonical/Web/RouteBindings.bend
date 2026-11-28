import Base
import ../Application/Journal.openapi.yaml as Api
import ../../../libs/http/Http.bend as Http
import ../../../src/Bwf/Controller.bend as Controller
import ../../../src/Bwf/Router.bend as Router
import ./Controller/Articles/Index.bend as ArticleIndex
import ./Controller/Articles/Show.bend as ArticleShow
import ./Controller/Articles/Editor.bend as ArticleEditor
import ./Controller/Articles/Create.bend as ArticleCreate
import ./Controller/Articles/Delete.bend as ArticleDelete
import ./Controller/Articles/Favorite.bend as Favorite
import ./Controller/Articles/Comment.bend as Comment
import ./Controller/Profiles/Show.bend as Profile
import ./Controller/Profiles/Follow.bend as Follow
import ./Controller/Account/Settings.bend as Settings
import ./Controller/Account/Page.bend as AccountPage
import ./Controller/Account/Login.bend as AccountLogin
import ./Controller/Account/Register.bend as AccountRegister
import ./Controller/Account/Logout.bend as AccountLogout
import ./Controller/Api/Articles.bend as ApiArticles
import ./Controller/Api/Docs.bend as ApiDocs
import ./Controller/Health/Check.bend as HealthCheck
import ./View/Layout.bsx as Layout

def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnHome{}: ArticleIndex.action
    case Api.OnHealth{}: HealthCheck.action
    case Api.OnListArticles{}: ApiArticles.action
    case Api.OnOpenApi{}: ApiDocs.action
    case Api.OnEditor{}: ArticleEditor.action
    case Api.OnNewArticle{}: ArticleEditor.action
    case Api.OnSettings{}: Settings.action
    case Api.OnAccount{}: AccountPage.action
    case Api.OnRegisterPage{}: AccountPage.register
    case Api.OnArticle{}: ArticleShow.article
    case Api.OnArticleAlias{}: ArticleShow.alias
    case Api.OnEditArticle{}: ArticleEditor.edit
    case Api.OnProfile{}: Profile.action
    case Api.OnProfileFavorites{}: Profile.favorites
    case Api.OnLogin{}: AccountLogin.action
    case Api.OnRegister{}: AccountRegister.action
    case Api.OnLogout{}: AccountLogout.action
    case Api.OnSaveSettings{}: Settings.save
    case Api.OnCreateArticle{}: ArticleCreate.action
    case Api.OnUpdateArticle{}: ArticleCreate.update
    case Api.OnDeleteArticle{}: ArticleDelete.action
    case Api.OnDeleteArticleAlias{}: ArticleDelete.action
    case Api.OnFavorite{}: Favorite.add
    case Api.OnUnfavorite{}: Favorite.remove
    case Api.OnComment{}: Comment.add
    case Api.OnDeleteComment{}: Comment.remove
    case Api.OnFollow{}: Follow.add
    case Api.OnUnfollow{}: Follow.remove

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~Layout.default_layout, Api.mount(~handler), config, request)
