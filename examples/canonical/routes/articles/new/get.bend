import Base
import ../../../Gen/Api.bend as GenApi
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ../../editor/get.bend as Show

def action(locale: GenMessages.Locale, context: Controller.SignedIn) -> IO(GenApi.MemberPageResponse):
  Show.action(locale, context)
