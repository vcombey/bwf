import Base
import ../../../libs/http/Http.bend as Http
import ../../../src/Bwf/Controller.bend as Controller
import ../../../src/Bwf/Router.bend as Router
import ../../../src/Bwf/Route.bend as Route
import ./Routes.bend as Routes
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
import ./Controller/Account/Authentication.bend as Authentication
import ./Controller/Account/Page.bend as AccountPage
import ./Controller/Account/Login.bend as AccountLogin
import ./Controller/Account/Register.bend as AccountRegister
import ./Controller/Account/Logout.bend as AccountLogout
import ./Controller/Api/Articles.bend as ApiArticles
import ./Controller/Api/Docs.bend as ApiDocs
import ./Controller/Health/Check.bend as HealthCheck
import ./View/Layout.bsx as Layout

def routes() -> List<&1, Router.Endpoint>:
  [
    Router.handled_by(~Unit, ~Routes.health(), ~HealthCheck.action),
    Router.bind(~Unit, ~Routes.home(), ~ArticleIndex.action),
    Router.handled_by(~Unit, ~Routes.api_articles(), ~ApiArticles.action),
    Router.handled_by(~Unit, ~Routes.openapi(), ~ApiDocs.action),
    Router.signed_in(~Unit, ~Routes.editor(), ~ArticleEditor.action),
    Router.signed_in(~Unit, ~Route.static("GET", "/articles/new"), ~ArticleEditor.action),
    Router.signed_in(~String, ~Routes.edit_article(), ~ArticleEditor.edit),
    Router.with_session(~Unit, ~Routes.account(), ~AccountPage.action),
    Router.with_session(~Unit, ~Routes.register_page(), ~AccountPage.register),
    Router.signed_in(~Unit, ~Routes.settings(), ~Settings.action),
    Router.protected_form(~Unit, ~Settings.Form, Routes.save_settings(), Settings.decode_form, Settings.save),
    Router.bind(~String, ~Routes.profile(), ~(config => name => request => Profile.action(~False{}, config, name, request))),
    Router.bind(~String, ~Routes.profile_favorites(), ~(config => name => request => Profile.action(~True{}, config, name, request))),
    Router.protected_form(~String, ~Unit, Routes.follow(), Router.no_fields, Follow.add),
    Router.protected_form(~String, ~Unit, Routes.unfollow(), Router.no_fields, Follow.remove),
    Router.protected_form(~String, ~Unit, Routes.favorite(), Router.no_fields, Favorite.add),
    Router.protected_form(~String, ~Unit, Routes.unfavorite(), Router.no_fields, Favorite.remove),
    Router.protected_form(~String, ~String, Routes.comment(), Comment.text_field, Comment.add),
    Router.protected_form(~String, ~String, Routes.delete_comment(), Comment.comment_id, Comment.remove),
    Router.form(~Unit, ~Authentication.Credentials, ~Routes.login(), ~Authentication.decode_credentials, ~AccountLogin.action),
    Router.form(~Unit, ~AccountRegister.Registration, ~Routes.register(), ~AccountRegister.decode_form, ~AccountRegister.action),
    Router.form(~Unit, ~Unit, ~Routes.logout(), ~Router.no_fields, ~AccountLogout.action),
    Router.protected_form(~Unit, ~ArticleCreate.ArticleForm, Routes.create_article(), ArticleCreate.decode_form, ArticleCreate.action),
    Router.protected_form(~String, ~ArticleCreate.ArticleForm, Routes.update_article(), ArticleCreate.decode_form, ArticleCreate.update),
    Router.protected_form(~String, ~Unit, Routes.delete_article(), Router.no_fields, ArticleDelete.action),
    Router.protected_form(~String, ~Unit, Routes.article_route("POST", "/articles/:id/delete"), Router.no_fields, ArticleDelete.action),
    Router.with_session(~String, ~Routes.article(), ~ArticleShow.action),
    Router.with_session(~String, ~Routes.show_article(), ~ArticleShow.action)
  ]

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~Layout.default_layout, routes(), config, request)
