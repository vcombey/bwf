import Base
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

# url() supplies a typed GET destination in both redirect(...) and redirect_to(...).
def redirect(+line: String, +reply: String) -> String:
  +prefix : String = "return redirect("
  +text = String.trim_start(line)
  +family = String.take(reply,Nat.sub(String.length(reply),8n))
  alias = Maybe.default(&2, String, List.head(&2, String, String.split(reply,'.')), "")
  Lex.select(String,String.starts_with(text,prefix) && String.ends_with(text,")") && String.ends_with(reply,"Response"),
    _ => String.take(line,Nat.sub(String.length(line),String.length(text))) ++ "return " ++
      family ++ "303{" ++ alias ++ ".redirect_to(" ++ String.drop(text,String.length(prefix)) ++ "}",
    _ => line)

# The task is the final expression of the function. The declaration scanner
# supplies the end of the parameters even when they span several lines.
def expand(lines: List<&2,String>, masks: List<&2,String>, +reply: String) -> List<&2,String>:
  match lines masks:
    case +line <> tail +masked <> rest:
      +code = String.trim(masked)
      +body = expand(tail,rest,reply)
      +indent = String.take(line,Nat.sub(String.length(line),String.length(String.trim_start(line))))
      Lex.select(List<&2,String>, String.eq(code,"do Action.Task:"), _ =>
        (indent ++ "Action.run(" ++ reply ++ ", do Action.Task<" ++ reply ++ ", " ++ reply ++ ">:" ++
          String.drop(line,String.length(String.trim_end(masked)))) <> body,
        _ => Lex.select(List<&2,String>,String.starts_with(code,"return redirect("),
          _ => redirect(line,reply) <> body,_ => line <> body))
    case _ _: []

def rewrite(+source: String, +syntax: String, parts: String & String) -> String:
  (+signature,_) = parts
  +head = String.trim(signature)
  +start : String = "-> Action.Task<"
  +args = String.drop(head,String.length(start))
  +reply = String.trim(String.take(args,Nat.sub(String.length(args),1n)))
  +width = String.length(signature)
  +end = String.length(String.trim_end(syntax))
  Lex.select(String,String.starts_with(head,start) && String.ends_with(head,">") &&
      Bool.not(String.contains(reply,",")), _ =>
    +body = String.drop(String.take(source,end),width)
    mask = String.drop(String.take(syntax,end),width)
    " -> IO(" ++ reply ++ ")" ++ String.join(expand(String.split(body,'\n'),String.split(mask,'\n'),reply),"\n") ++
      ")" ++ String.drop(source,end), _ => source)

# Walk back to front so replacements never invalidate an earlier offset.
def functions(items: List<&2,D.Function>, +source: String, +syntax: String) -> String:
  match items:
    case Nil{}: source
    case D.Function{_,+at,_,_,_} <> +rest:
      +cursor : Lex.Cursor = Lex.Cursor{String.drop(syntax,at),at}
      +end = Lex.at(D.body_end(D.next_line(cursor)))
      +mask = String.take(Lex.text(cursor),Nat.sub(end,at))
      Lex.select(String,String.contains(mask,"do Action.Task:"),_ =>
        raw = String.take(String.drop(source,at),Nat.sub(end,at))
        body = rewrite(raw,mask,Text.split_first(mask,':'))
        functions(rest,String.take(source,at) ++ body ++ String.drop(source,end),syntax),
        _ => functions(rest,source,syntax))

def lower(+source: String, masked: String) -> String:
  +syntax = D.mask(Lex.Cursor{masked,0n})
  functions(D.functions(Lex.Cursor{syntax,0n},[]),source,syntax)
