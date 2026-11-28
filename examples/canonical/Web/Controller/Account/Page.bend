import Base
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../View/Account.bsx as AccountView

def action(context: Controller.Context, params: Unit) -> IO(Controller.Response):
  IO.pure(Controller.Response, Controller.render("Sign in", AccountView.login()))

def register(context: Controller.Context, params: Unit) -> IO(Controller.Response):
  IO.pure(Controller.Response, Controller.render("Create an account", AccountView.register()))
