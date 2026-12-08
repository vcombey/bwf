import Base
import ./RefreshPolicy.bend as Refresh
import ./RefreshScope.bend as Scope
import ../../libs/html/Html.bend as Html
import ../../libs/http/Static.bend as Static

def assets() -> Html.Html:
  Html.script_module(Static.asset_path("bwf-auto-refresh.mjs"))

def tracked(-R: Type, accepted: Bool, unchanged: R, render: IO(R)) -> IO(R):
  match accepted:
    case False{}: IO.pure(R, unchanged)
    case True{}: render

def autoRefreshWith(-R: Type, predicate: Refresh.Filter, unchanged: R, render: IO(R)) -> IO(R):
  Refresh.Filter{tables, decide} = predicate
  do IO<R>:
    changes : String <- Scope.begin(tables)
    tracked(R, Refresh.decide(changes, decide), unchanged, render)
