import Base
import ./Decimal.bend as Decimal
import ../../libs/json/Json.bend as Json

@unsafe
def equal(a: Json.Json, b: Json.Json) -> Bool:
  match a b:
    case Json.Obj{+xs} Json.Obj{+ys}: Nat.is_eq(List.length(&2, Sigma<&2, &2, String, _ => Json.Json>, xs),
      List.length(&2, Sigma<&2, &2, String, _ => Json.Json>, ys)) && equal_fields(xs, Json.Obj{ys})
    case Json.Arr{xs} Json.Arr{ys}: equal_items(xs, ys)
    case Json.Number{x} Json.Number{y}: String.eq(Decimal.canonical(x), Decimal.canonical(y))
    case Json.Boolean{x} Json.Boolean{y}: U32.is_eq(Bool.to_u32(x), Bool.to_u32(y))
    case Json.Str{x} Json.Str{y}: String.eq(x, y)
    case Json.Null{} Json.Null{}: True{}
    case _ _: False{}

@unsafe
def equal_items(xs: List<&2, Json.Json>, ys: List<&2, Json.Json>) -> Bool:
  match xs ys:
    case Nil{} Nil{}: True{}
    case x <> rest y <> more: equal(x, y) && equal_items(rest, more)
    case _ _: False{}

def has_value(found: Maybe<&2, Json.Json>, expected: Json.Json) -> Bool:
  match found:
    case Some{value}: equal(value, expected)
    case None{}: False{}

@unsafe
def equal_fields(xs: List<&2, Sigma<&2, &2, String, _ => Json.Json>>, +other: Json.Json) -> Bool:
  match xs:
    case Nil{}: True{}
    case (key, value) <> rest: has_value(Json.field(other, key), value) && equal_fields(rest, other)
