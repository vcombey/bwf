import Base
import ./Book.bend as Book
import ./Chapters/English.bsx as En
import ./Chapters/JournalTutorial.bsx as Tutorial
import ./Chapters/GettingStarted.bsx as Start
import ./Chapters/Web.bsx as Web
import ./Chapters/Database.bsx as Db
import ./Chapters/Frontend.bsx as Frontend
import ./Chapters/Features.bsx as Features
import ./Chapters/Operations.bsx as Ops
import ./Chapters/ReferenceExtras.bsx as Extra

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
    Book.Part{"tutoriel", label(french, "Tutorial", "Tutoriel"), [
      pick(french, _ => Tutorial.journal(), _ => Tutorial.journal_fr())
    ]},
    Book.Part{"debuter", label(french, "Start and orient yourself", "Premiers pas"), [
      pick(french, _ => Extra.installation_en(), _ => Start.installation()),
      pick(french, _ => En.premiere_page(), _ => Start.premiere_page()),
      pick(french, _ => En.philosophie(), _ => Extra.philosophie()),
      pick(french, _ => Extra.architecture_en(), _ => Start.architecture())
    ]},
    Book.Part{"fondamentaux", label(french, "Routes, views, and forms", "Routes, vues et formulaires"), [
      pick(french, _ => En.routage(), _ => Web.routage()),
      pick(french, _ => En.controleurs(), _ => Web.controleurs()),
      pick(french, _ => En.vues_bsx(), _ => Web.vues_bsx()),
      pick(french, _ => En.formulaires(), _ => Web.formulaires()),
      pick(french, _ => En.validation(), _ => Extra.validation()),
      pick(french, _ => En.json(), _ => Extra.json())
    ]},
    Book.Part{"donnees", label(french, "Data and access", "Données et accès"), [
      pick(french, _ => En.migrations(), _ => Db.migrations()),
      pick(french, _ => En.sql_type(), _ => Db.sql_type()),
      pick(french, _ => En.relations_sql(), _ => Extra.relations_sql()),
      pick(french, _ => En.transactions_sql(), _ => Extra.transactions_sql()),
      pick(french, _ => En.sessions(), _ => Db.sessions()),
      pick(french, _ => En.authentification(), _ => Extra.authentification()),
      pick(french, _ => En.autorisation(), _ => Extra.autorisation())
    ]},
    Book.Part{"interface", label(french, "Browser updates and Journal examples", "Navigateur et exemples du Journal"), [
      pick(french, _ => En.assets(), _ => Frontend.assets()),
      pick(french, _ => Extra.translations_en(), _ => Frontend.translations()),
      pick(french, _ => En.htmx(), _ => Frontend.htmx()),
      pick(french, _ => Extra.auto_refresh_en(), _ => Frontend.auto_refresh()),
      pick(french, _ => Extra.fragments_en(), _ => Frontend.fragments_actifs()),
      pick(french, _ => En.pagination(), _ => Features.pagination()),
      pick(french, _ => En.flux_social(), _ => Extra.flux_social())
    ]},
    Book.Part{"operation", label(french, "Develop and operate", "Développement et exploitation"), [
      pick(french, _ => En.tests(), _ => Ops.tests()),
      pick(french, _ => En.deploiement(), _ => Ops.deploiement()),
      pick(french, _ => En.depannage(), _ => Ops.depannage())
    ]}
  ]
