import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Controller.bend as Controller

import ../../editor/get.bend as Show

def action(context: Controller.SignedIn) -> IO(GenApi.MemberPageResponse):
  Show.action(context)
