import Base
import ../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html

def action(context: Controller.Config) -> IO(Gen.HomeResponse):
  do IO<Gen.HomeResponse>:
    return Gen.Home200{
      <><h1>__BWF_PROJECT_NAME__</h1>
        <p>Edit <code>routes/get.bend</code> to change this page.</p></>}
