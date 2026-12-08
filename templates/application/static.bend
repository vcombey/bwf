import Base
import Bwf.Controller as Controller
import Bwf.StaticSite as StaticSite
import ./main.bend as App

def main() -> IO(Unit):
  StaticSite.export(~(request => App.app(Controller.Config{"", "/", False{}}, request)), ["/"])
