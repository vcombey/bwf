import Base

type Mode is Data:
  Public{}
  Session{}
  SignedIn{}
  Visitor{}

def parse(name: String) -> Result<&2, &2, String, Mode>:
  match name:
    case "public": Done{Public{}}
    case "session": Done{Session{}}
    case "signed-in": Done{SignedIn{}}
    case "visitor": Done{Visitor{}}
    case _: Fail{"Unknown access policy"}

def context(policy: Mode) -> String:
  match policy:
    case Public{}: "Controller.Config"
    case Session{}: "Controller.Context"
    case SignedIn{}: "Controller.SignedIn"
    case Visitor{}: "Contract.Visitor"

def name(policy: Mode) -> String:
  match policy:
    case Public{}: "public"
    case Session{}: "session"
    case SignedIn{}: "signed-in"
    case Visitor{}: "visitor"

def signed(policy: Mode) -> Bool:
  match policy:
    case SignedIn{}: True{}
    case _: False{}

def session(policy: Mode) -> Bool:
  match policy:
    case Session{}: True{}
    case SignedIn{}: True{}
    case _: False{}

def visitor(policy: Mode) -> Bool:
  match policy:
    case Visitor{}: True{}
    case _: False{}
