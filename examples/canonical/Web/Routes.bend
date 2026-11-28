import Base
import ../../../libs/http/Text.bend as Text
import ../../../src/Bwf/Route.bend as Route

def path(route: Route.Route<Unit>) -> String:
  Route.pattern_of(Unit, route)

def home() -> Route.Route<Unit>:
  Route.static("GET", "/")

def editor() -> Route.Route<Unit>:
  Route.static("GET", "/editor")

def create_article() -> Route.Route<Unit>:
  Route.static("POST", "/articles")

def account() -> Route.Route<Unit>:
  Route.static("GET", "/login")

def login() -> Route.Route<Unit>:
  Route.static("POST", "/login")

def register() -> Route.Route<Unit>:
  Route.static("POST", "/register")

def logout() -> Route.Route<Unit>:
  Route.static("POST", "/logout")

def health() -> Route.Route<Unit>:
  Route.static("GET", "/healthz")

def openapi() -> Route.Route<Unit>:
  Route.static("GET", "/docs/openapi.json")

def id_value(value: Maybe<&2, String>) -> Result<&2, &2, String, String>:
  match value:
    case None{}: Fail{"Missing article id"}
    case Some{x}: Done{x}

def id(fields: List<&2, Text.Field>) -> Result<&2, &2, String, String>:
  id_value(Text.lookup(fields, "id"))

def show_article() -> Route.Route<String>:
  Route.Route{"GET", "/articles/:id", id, value => [Text.Field{"id", value}]}

def delete_article() -> Route.Route<String>:
  Route.Route{"POST", "/article/:id/delete", id, value => [Text.Field{"id", value}]}

def api_articles() -> Route.Route<Unit>:
  Route.static("GET", "/api/articles")

def register_page() -> Route.Route<Unit>:
  Route.static("GET", "/register")

def settings() -> Route.Route<Unit>:
  Route.static("GET", "/settings")

def save_settings() -> Route.Route<Unit>:
  Route.static("POST", "/settings")

def article_route(method: String, pattern: String) -> Route.Route<String>:
  Route.Route{method, pattern, id, value => [Text.Field{"id", value}]}

def article() -> Route.Route<String>:
  article_route("GET", "/article/:id")

def edit_article() -> Route.Route<String>:
  article_route("GET", "/editor/:id")

def update_article() -> Route.Route<String>:
  article_route("POST", "/editor/:id")

def favorite() -> Route.Route<String>:
  article_route("POST", "/article/:id/favorite")

def unfavorite() -> Route.Route<String>:
  article_route("POST", "/article/:id/unfavorite")

def comment() -> Route.Route<String>:
  article_route("POST", "/article/:id/comments")

def delete_comment() -> Route.Route<String>:
  article_route("POST", "/article/:id/comments/delete")

def profile() -> Route.Route<String>:
  article_route("GET", "/profile/:id")

def profile_favorites() -> Route.Route<String>:
  article_route("GET", "/profile/:id/favorites")

def follow() -> Route.Route<String>:
  article_route("POST", "/profile/:id/follow")

def unfollow() -> Route.Route<String>:
  article_route("POST", "/profile/:id/unfollow")

def url(route: Route.Route<String>, value: String) -> String:
  Result.default(&2, &2, String, String, Route.path_to(String, route, value), "/")
