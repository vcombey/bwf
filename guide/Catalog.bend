import Base
import ./Book.bend as Book
import ./Chapters/GettingStarted.bend as Start
import ./Chapters/JournalTutorial.bend as Tutorial
import ./Chapters/CoreConcepts.bend as Core
import ./Chapters/CoreViews.bend as Views
import ./Chapters/CommonFeatures.bend as Common
import ./Chapters/Frontend.bend as Frontend
import ./Chapters/GoingFurtherSql.bend as FurtherSql
import ./Chapters/GoingFurtherMore.bend as FurtherMore
import ./Chapters/Production.bend as Production

def pick(french: Bool, en: Unit -> Book.Chapter, fr: Unit -> Book.Chapter) -> Book.Chapter:
  match french:
    case True{}: fr(Unit{})
    case False{}: en(Unit{})

def label(french: Bool, en: String, fr: String) -> String:
  match french:
    case True{}: fr
    case False{}: en

def parts(+french: Bool) -> List<&2, Book.Part>:
  [
    Book.Part{"getting-started", label(french, "1. Getting Started", "1. Premiers pas"), [
      pick(french, _ => Start.installation_en(), _ => Start.installation_fr()),
      pick(french, _ => Tutorial.journal(), _ => Tutorial.journal_fr()),
      pick(french, _ => Start.architecture_en(), _ => Start.architecture_fr())
    ]},
    Book.Part{"core-concepts", label(french, "2. Core Concepts", "2. Concepts fondamentaux"), [
      pick(french, _ => Core.migrations_en(), _ => Core.migrations_fr()),
      pick(french, _ => Core.routing_en(), _ => Core.routing_fr()),
      pick(french, _ => Core.controllers_en(), _ => Core.controllers_fr()),
      pick(french, _ => Views.views_en(), _ => Views.views_fr()),
      pick(french, _ => Views.forms_en(), _ => Views.forms_fr()),
      pick(french, _ => Views.validation_en(), _ => Views.validation_fr())
    ]},
    Book.Part{"common-features", label(french, "3. Common Features", "3. Fonctionnalités courantes"), [
      pick(french, _ => Common.authentication_en(), _ => Common.authentication_fr()),
      pick(french, _ => Common.authorization_en(), _ => Common.authorization_fr()),
      pick(french, _ => Common.json_api_en(), _ => Common.json_api_fr()),
      pick(french, _ => Common.sessions_en(), _ => Common.sessions_fr())
    ]},
    Book.Part{"frontend", label(french, "4. Frontend", "4. Frontend"), [
      pick(french, _ => Frontend.auto_refresh_en(), _ => Frontend.auto_refresh_fr()),
      pick(french, _ => Frontend.htmx_en(), _ => Frontend.htmx_fr()),
      pick(french, _ => Frontend.assets_en(), _ => Frontend.assets_fr())
    ]},
    Book.Part{"going-further", label(french, "5. Going Further", "5. Aller plus loin"), [
      pick(french, _ => FurtherSql.typed_sql_en(), _ => FurtherSql.typed_sql_fr()),
      pick(french, _ => FurtherSql.relationships_en(), _ => FurtherSql.relationships_fr()),
      pick(french, _ => FurtherSql.transactions_en(), _ => FurtherSql.transactions_fr()),
      pick(french, _ => FurtherMore.pagination_en(), _ => FurtherMore.pagination_fr()),
      pick(french, _ => FurtherMore.i18n_en(), _ => FurtherMore.i18n_fr()),
      pick(french, _ => FurtherMore.testing_en(), _ => FurtherMore.testing_fr())
    ]},
    Book.Part{"production", label(french, "6. Production", "6. Production"), [
      pick(french, _ => Production.deployment_en(), _ => Production.deployment_fr()),
      pick(french, _ => Production.troubleshooting_en(), _ => Production.troubleshooting_fr())
    ]}
  ]
