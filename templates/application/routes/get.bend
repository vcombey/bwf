import Base
import Bwf.Controller as Controller
import Bwf.Html as Html
import ../openapi.yaml as Api

def action(context: Controller.Config) -> IO(Api.HomeResponse):
  do IO<Api.HomeResponse>:
    return Api.Home200{
      <><h1>__BWF_PROJECT_NAME__</h1>
        <p>Edit <code>routes/get.bend</code> to change this page.</p></>}
