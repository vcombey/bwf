import Base
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/StaticSite.bend as StaticSite
import ./main.bend as App

def main() -> IO(Unit):
  StaticSite.export(~(request => App.app(Controller.Config{"", "/", False{}}, request)), ["/"])
