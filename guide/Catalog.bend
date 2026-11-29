import Base
import ./Book.bend as Book
import ./Chapters/GettingStarted.bsx as GettingStarted
import ./Chapters/Web.bsx as Web
import ./Chapters/Database.bsx as Database
import ./Chapters/Frontend.bsx as Frontend
import ./Chapters/Features.bsx as Features
import ./Chapters/Operations.bsx as Operations

def parts() -> List<&2, Book.Part>:
  [GettingStarted.part(), Web.part(), Database.part(), Frontend.part(), Features.part(), Operations.part()]
