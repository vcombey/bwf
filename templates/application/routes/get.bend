import Base
import ../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Html.bend as Html

def action(context: Controller.Config) -> IO(GenApi.HomeResponse):
  do IO<GenApi.HomeResponse>:
    return GenApi.Home200{
      <><h1>__BWF_PROJECT_NAME__</h1>
        <p>Edit <code>routes/get.bend</code> to change this page.</p></>}
