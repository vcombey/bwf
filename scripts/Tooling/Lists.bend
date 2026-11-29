import Base

def any(~S: Data, ~A: Data, ~predicate: S -> A -> Bool, items: List<&2, A>, +state: S) -> Bool:
  match items:
    case Nil{}: False{}
    case item <> rest: List.any.if(_ => any(~S, ~A, ~predicate, rest, state), predicate(state, item))

def all(~S: Data, ~A: Data, ~predicate: S -> A -> Bool, items: List<&2, A>, +state: S) -> Bool:
  match items:
    case Nil{}: True{}
    case item <> rest: List.all.if(_ => all(~S, ~A, ~predicate, rest, state), predicate(state, item))

def find(~S: Data, ~A: Data, ~predicate: S -> A -> Bool, items: List<&2, A>, +state: S) -> Maybe<&2, A>:
  match items:
    case Nil{}: None{}
    case +item <> rest: List.find.if(A, item, _ => find(~S, ~A, ~predicate, rest, state), predicate(state, item))
