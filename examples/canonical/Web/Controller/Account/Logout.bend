import Base
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Routes.bend as Routes

def action(context: Controller.Context, params: Unit, input: Unit) -> IO(Controller.Response):
  Controller.sign_out(context, Controller.redirect_to(Unit, Routes.home(), Unit{}))
