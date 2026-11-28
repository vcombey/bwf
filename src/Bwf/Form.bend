import Base
import ../../libs/http/Text.bend as Text
import ../../libs/http/Http.bend as Http

type Error is Data:
  Error{field: String, message: String}

def nonempty(name: String, +value: String) -> Result<&2, &2, Error, String>:
  Text.choose(Result<&2, &2, Error, String>, String.is_empty(String.trim(value)), Fail{Error{name, "Required"}}, Done{value})

def required(fields: List<&2, Text.Field>, +name: String) -> Result<&2, &2, Error, String>:
  nonempty(name, Text.value_or(Text.lookup(fields, name), ""))

def max_length(name: String, +value: String, max: Nat) -> Result<&2, &2, Error, String>:
  Text.choose(Result<&2, &2, Error, String>, Nat.is_le(String.length(value), max), Done{value}, Fail{Error{name, "Too long"}})

def unsigned_result(name: String, value: Maybe<&2, U32>) -> Result<&2, &2, Error, U32>:
  match value:
    case None{}: Fail{Error{name, "Expected unsigned integer"}}
    case Some{x}: Done{x}

def unsigned(name: String, value: String) -> Result<&2, &2, Error, U32>:
  unsigned_result(name, U32.read(value))

def parse(+request: Http.Request) -> Result<&2, &2, String, List<&2, Text.Field>>:
  Text.choose(Result<&2, &2, String, List<&2, Text.Field>>, String.starts_with(Text.value_or(Http.header(request, "content-type"), ""), "application/x-www-form-urlencoded"), Text.form(Http.request_body(request)), Fail{"Expected form content type"})
