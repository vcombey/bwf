import Base
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../HtmlSyntax/Urls.bend as Urls
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# A terminal redirect uses the same checked GET literal and capture arguments
# as url(). Keep a Destination, never convert an arbitrary string to a redirect.
def target(parts: String & String, family: String, original: String) -> String:
  (+alias,+name) = parts
  Text.choose(String,Names.simple_identifier(alias) && String.starts_with(name,"url_"),
    family ++ "303{" ++ alias ++ ".redirect_to(" ++ alias ++ ".target_" ++ String.drop(name,4n) ++ ")}",original)

# Inline HTML processing can already have resolved the URL in this module.
def destination(parsed: Urls.ResultOf(String), family: String, original: String) -> String:
  match parsed:
    case Done{call}: target(Text.split_first(call,'.'),family,original)
    case Fail{_}: original

def redirect(+line: String, +reply: String, routes: Json.Json) -> String:
  +prefix : String = "return redirect("
  +text = String.trim_start(line)
  +family = String.take(reply,Nat.sub(String.length(reply),8n))
  Lex.select(String,String.starts_with(text,prefix) && String.ends_with(text,"))") && String.ends_with(reply,"Response"),
    _ => +args = String.drop(text,String.length(prefix))
      raw = String.take(args,Nat.sub(String.length(args),1n))
      String.take(line,Nat.sub(String.length(line),String.length(text))) ++ "return " ++
        destination(Urls.rewrite(raw,0n,routes),family,String.drop(text,7n)),
    _ => line)

# The task is the final expression of the function. The declaration scanner
# supplies the end of the parameters even when they span several lines.
def expand(lines: List<&2,String>, masks: List<&2,String>, +reply: String, +routes: Json.Json) -> List<&2,String>:
  match lines masks:
    case +line <> tail +masked <> rest:
      +code = String.trim(masked)
      +body = expand(tail,rest,reply,routes)
      +indent = String.take(line,Nat.sub(String.length(line),String.length(String.trim_start(line))))
      Lex.select(List<&2,String>, String.eq(code,"do Action.Task:"), _ =>
        (indent ++ "Action.run(" ++ reply ++ ", do Action.Task<" ++ reply ++ ", " ++ reply ++ ">:" ++
          String.drop(line,String.length(String.trim_end(masked)))) <> body,
        _ => Lex.select(List<&2,String>,String.starts_with(code,"return redirect("),
          _ => redirect(line,reply,routes) <> body,_ => line <> body))
    case _ _: []

def rewrite(+source: String, +syntax: String, +routes: Json.Json, parts: String & String) -> String:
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
    " -> IO(" ++ reply ++ ")" ++ String.join(expand(String.split(body,'\n'),String.split(mask,'\n'),reply,routes),"\n") ++
      ")" ++ String.drop(source,end), _ => source)

# Walk back to front so replacements never invalidate an earlier offset.
def functions(items: List<&2,D.Function>, +source: String, +syntax: String, +routes: Json.Json) -> String:
  match items:
    case Nil{}: source
    case D.Function{_,+at,_,_,_} <> +rest:
      +cursor : Lex.Cursor = Lex.Cursor{String.drop(syntax,at),at}
      +end = Lex.at(D.body_end(D.next_line(cursor)))
      +mask = String.take(Lex.text(cursor),Nat.sub(end,at))
      Lex.select(String,String.contains(mask,"do Action.Task:"),_ =>
        raw = String.take(String.drop(source,at),Nat.sub(end,at))
        body = rewrite(raw,mask,routes,Text.split_first(mask,':'))
        functions(rest,String.take(source,at) ++ body ++ String.drop(source,end),syntax,routes),
        _ => functions(rest,source,syntax,routes))

def lower(+source: String, masked: String, routes: Json.Json) -> String:
  +syntax = D.mask(Lex.Cursor{masked,0n})
  functions(D.functions(Lex.Cursor{syntax,0n},[]),source,syntax,routes)
