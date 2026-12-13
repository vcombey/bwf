import Base
import ../../libs/http/Http.bend as Http
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Text.bend as Text

def first(~Locale: Data, exact: Maybe<&2, Locale>, parent: Maybe<&2, Locale>) -> Maybe<&2, Locale>:
  match exact:
    case Some{locale}: Some{locale}
    case None{}: parent

def lookup(~Locale: Data, ~decode: String -> Maybe<&2, Locale>, parts: List<&2, String>) -> Maybe<&2, Locale>:
  match parts:
    case Nil{}: None{}
    case part <> +rest:
      +code = String.join(List.reverse(&2, String, part <> rest), "-")
      first(~Locale, decode(code), lookup(~Locale, ~decode, rest))

def quality(name: String, value: String) -> U32:
  match name:
    case "": 1000
    case "q": Maybe.default(&2, U32, Accept.weight(Text.split_first(String.trim(value), '.')), 0)
    case _: 0

def parameter_quality(field: String & String) -> U32:
  (name, value) = field
  quality(String.to_lower(String.trim(name)), value)

type Preference<-Locale: Data> is Data:
  Preference{locale: Locale, quality: U32}

def prefer(~Locale: Data, candidate: Maybe<&2, Locale>, +q: U32, +best: Preference<Locale>) -> Preference<Locale>:
  match candidate best:
    case Some{locale} Preference{other, weight}:
      Text.choose(Preference<Locale>, U32.is_gt(q, 0) && U32.is_ge(q, weight), Preference{locale, q}, Preference{other, weight})
    case None{} previous: previous

def consider(~Locale: Data, ~decode: String -> Maybe<&2, Locale>, range: String & String, best: Preference<Locale>) -> Preference<Locale>:
  (code, parameters) = range
  q = parameter_quality(Text.split_first(String.trim(parameters), '='))
  candidate = lookup(~Locale, ~decode, List.reverse(&2, String, String.split(String.trim(code), '-')))
  prefer(~Locale, candidate, q, best)

def choose(~Locale: Data, ~decode: String -> Maybe<&2, Locale>, ranges: List<&2, String>, fallback: Locale) -> Preference<Locale>:
  match ranges:
    case Nil{}: Preference{fallback, 0}
    case range <> rest:
      consider(~Locale, ~decode, Text.split_first(range, ';'), choose(~Locale, ~decode, rest, fallback))

def selected(~Locale: Data, result: Preference<Locale>) -> Locale:
  Preference{locale, _} = result
  locale

def preferred(~Locale: Data, ~decode: String -> Maybe<&2, Locale>, fallback: Locale, header: String) -> Locale:
  selected(~Locale, choose(~Locale, ~decode, String.split(header, ','), fallback))

def for_request(~L: Data, ~decode: String -> Maybe<&2,L>, fallback: L, request: Http.Request) -> L:
  preferred(~L,~decode,fallback,Text.value_or(Http.header(request,"accept-language"),""))
