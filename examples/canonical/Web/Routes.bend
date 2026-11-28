import Base
import ../../../libs/http/Text.bend as Text
import ../../../src/Bwf/Route.bend as Route

def unit(fields: List<&2, Text.Field>) -> Result<&2, &2, String, Unit>:
  Done{Unit{}}

def id_value(value: Maybe<&2, String>) -> Result<&2, &2, String, String>:
  match value:
    case None{}: Fail{"Missing article id"}
    case Some{x}: Done{x}

def id(fields: List<&2, Text.Field>) -> Result<&2, &2, String, String>:
  id_value(Text.lookup(fields, "id"))

def show_article() -> Route.Route<String>:
  Route.Route{"GET", "/articles/:id", id, value => [Text.Field{"id", value}]}

def delete_article() -> Route.Route<String>:
  Route.Route{"POST", "/articles/:id/delete", id, value => [Text.Field{"id", value}]}

def api_articles() -> Route.Route<Unit>:
  Route.Route{"GET", "/api/articles", unit, value => []}
