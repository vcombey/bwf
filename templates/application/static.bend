import Base
import Bwf.StaticSite as StaticSite
import ./RouteBindings.bend as Routes

def main() -> IO(Unit):
  StaticSite.export(~Routes.app, ["/"])
