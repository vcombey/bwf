import Base
import ./Domain.bend as D
import ../../libs/http/Text.bend as Text

# The boolean arguments are exactly the predicate's operands. Matching them
# yields either the first failing constraint or a proof of their conjunction.
def bounded(rules: List<&2,D.Rule>) -> Bool:
  match rules:
    case D.MinLength{_} <> _: True{}
    case D.MaxLength{_} <> _: True{}
    case _: False{}

def failures(rules: List<&2,D.Rule>, +name: String) -> List<&2,String>:
  match rules:
    case Nil{}: []
    case D.MinLength{n} <> rest: (name ++ "TooShort{" ++ n ++ "n}") <> failures(rest,name)
    case D.MaxLength{n} <> rest: (name ++ "TooLong{" ++ n ++ "n}") <> failures(rest,name)
    case _: [name ++ "Malformed{}"]

def checks(rules: List<&2,D.Rule>) -> List<&2,String>:
  match rules:
    case Nil{}: []
    case D.MinLength{n} <> rest: D.emit(D.MinLength{n}) <> checks(rest)
    case D.MaxLength{n} <> rest: D.emit(D.MaxLength{n}) <> checks(rest)
    case other: ["(" ++ String.join(D.checks(other)," && ") ++ ")"]

def variants(rules: List<&2,D.Rule>, +name: String) -> String:
  match rules:
    case Nil{}: ""
    case D.MinLength{_} <> rest: "\n  " ++ name ++ "TooShort{minimum: Nat}" ++ variants(rest,name)
    case D.MaxLength{_} <> rest: "\n  " ++ name ++ "TooLong{maximum: Nat}" ++ variants(rest,name)
    case _: "\n  " ++ name ++ "Malformed{}"

def wildcards(xs: List<&2,String>) -> String:
  match xs:
    case Nil{}: ""
    case _ <> rest: " _" ++ wildcards(rest)

def arms(errors: List<&2,String>, +prefix: String) -> String:
  match errors:
    case Nil{}: "\n    case" ++ prefix ++ ": Done{Unit{}}"
    case err <> +rest:
      "\n    case" ++ prefix ++ " False{}" ++ wildcards(rest) ++ ": Fail{" ++ err ++ "}" ++ arms(rest,prefix ++ " True{}")

# Normalize the typed form value only. Form.raw keeps the submitted string for redisplay.
def email(rules: List<&2,D.Rule>) -> Bool:
  match rules:
    case Nil{}: False{}
    case D.Format{"email"} <> _: True{}
    case _ <> rest: email(rest)

def source(+name: String, +rules: List<&2,D.Rule>) -> String:
  input = Text.choose(String,email(rules),"(raw: String)", "(+value: String)")
  normalize = Text.choose(String,email(rules),"  +value = String.trim(raw)\n","")
  +tests = checks(rules)
  +vars = List.take(&2,String,["a","b","c"],List.length(&2,String,tests))
  +result = "Result<&2,&2," ++ name ++ "Error,"
  +proof = "Url.Proof(valid_" ++ name ++ "(value))"
  "\n\ntype " ++ name ++ "Error is Data:" ++ variants(rules,name) ++
    "\n\ndef prove_" ++ name ++ "(" ++ String.join(vars,": Bool, ") ++ ": Bool) -> " ++ result ++ "Url.Proof(" ++ String.join(vars," && ") ++ ")>:\n  match " ++ String.join(vars," ") ++ ":" ++ arms(failures(rules,name),"") ++
    "\n\ndef refine_" ++ name ++ input ++ " -> " ++ result ++ name ++ ">:\n" ++ normalize ++ "  do " ++ result ++ name ++ ">:\n    proof : " ++ proof ++ " <- prove_" ++ name ++ "(" ++ String.join(tests,", ") ++ ")\n    return " ++ name ++ "{value,proof}"
