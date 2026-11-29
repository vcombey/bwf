import Base
import ./Inventory.bend as Inv
import ../OpenApiTests/Samples.bend as S
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as J

type Count is Data:
  Count{reason: String,n: Nat}

def bump(xs: List<&2,Count>,+reason: String) -> List<&2,Count>:
  match xs:
    case Nil{}: [Count{reason,1n}]
    case Count{+k,+n} <> +rest:
      Lex.select(List<&2,Count>,String.eq(k,reason),_ => Count{k,Nat.add(n,1n)} <> rest,_ => Count{k,n} <> bump(rest,reason))

def first(parts: String & String) -> String:
  (head,_) = parts
  head

def reason(parts: String & String,msg: String) -> String:
  (prefix,+suffix) = parts
  first(Text.split_first(Text.choose(String,String.is_empty(suffix) || String.contains(prefix," "),msg,String.trim_start(suffix)),'['))

def label(+msg: String) -> String:
  reason(Text.split_first(msg,':'),msg)

def category(s: String) -> String:
  first(Text.split_first(s,' '))

def greater(a: Count,b: Count) -> Bool:
  Count{_,x} = a
  Count{_,y} = b
  Nat.is_le(y,x)

def show(xs: List<&2,Count>) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case Count{reason,n} <> rest: (Nat.show(n) ++ " × " ++ reason) <> show(rest)

def selected(+group: String,key: String) -> Bool:
  +k = category(key)
  Lex.select(Bool,String.eq(group,"operations"),_ => Inv.method(String.to_lower(k)),_ => String.eq(group,k))

def report(xs: Doc.Fields,+group: String,+n: Nat,+ok: Nat,+counts: List<&2,Count>) -> IO(Unit):
  match xs:
    case Nil{}:
      IO.print(group ++ " " ++ Nat.show(ok) ++ " / " ++ Nat.show(n) ++ "  " ++ String.join(show(List.take(&2,Count,List.sort(~Count,~greater,counts),5n)),", "))
    case (key,value) <> +rest:
      +msg = Doc.text(value)
      +pass = String.eq(msg,"generated")
      Lex.select(IO(Unit),selected(group,key),_ => report(rest,group,Nat.add(n,1n),Text.choose(Nat,pass,Nat.add(ok,1n),ok),
        Lex.select(List<&2,Count>,pass,_ => counts,_ => bump(counts,label(msg)))),_ => report(rest,group,n,ok,counts))

def print(name: String,+rows: J.Json) -> IO(Unit):
  +xs = S.object_fields(rows)
  do IO<Unit>:
    IO.print(name ++ " full document: " ++ Doc.text(Doc.get(rows,"document")))
    report(xs,"schema",0n,0n,[])
    report(xs,"operations",0n,0n,[])
    report(xs,"wire",0n,0n,[])
