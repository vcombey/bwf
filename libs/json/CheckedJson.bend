import Base
import ./Json.bend as Json

# Database applications currently share Json.Json with BendHub 0.1.2.0.
# Its renderer trusts Number lexemes. Parsing the rendered string again
# would accept [Number{"1,2"}] as a different array. Remove this bridge
# once the pinned framework contains the checked Json.render.
def valid(fuel: Nat, pending: List<&2, Json.Json>) -> Bool:
  match fuel pending:
    case _ Nil{}: True{}
    case 0n _: False{}
    case 1n+n Json.Number{value} <> tail: Json.number_valid(value, 0) && valid(n, tail)
    case 1n+n Json.Arr{xs} <> tail: valid(n, List.append(&2, Json.Json, xs, tail))
    case 1n+n Json.Obj{(_, value) <> rest} <> tail: valid(n, value <> Json.Obj{rest} <> tail)
    case 1n+n _ <> tail: valid(n, tail)

def checked(value: Json.Json, ok: Bool) -> Result<&2, &2, String, String>:
  match ok:
    case True{}: Json.rendered(Json.collect(100000n, [Json.Value{value}], []))
    case False{}: Fail{"Invalid JSON number or oversized tree"}

def render(+value: Json.Json) -> Result<&2, &2, String, String>:
  checked(value, valid(100000n, [value]))
